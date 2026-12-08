nextflow.enable.types = true

process SPECIES_MAPPING {
    tag "${meta.id}"
    label 'process_medium'
    label 'array'

    conda "${moduleDir}/environment.yml"
    container 'community.wave.seqera.io/library/bwa_htslib_samtools:83b50ff84ead50d0'

    input:
    record(
        meta: Map,
        fastqs: List<Path>,
        indices: Bag<Path>,
        genomesheet: Path,
        subsample: Value<Integer>
    )

    stage:
    stageAs(indices, "indices/*")

    output:
    record(
        meta: meta,
        fastqs: fastqs,
        stats: file("${meta.id}.mapping_stats")
    )

    topic:
    record(tool: "bwa", version:eval("bwa 2>&1 | sed 's/^.*Version: //; s/Contact:.*\$//'")) >> 'versions'
    record(tool: "samtools", version:eval("samtools --version 2>&1 | sed 's/^.*samtools //; s/Using.*\$//'")) >> 'versions'

    script:
    def args = task.ext.args ?: ''
    def args2 = task.ext.args2 ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    def fastq_files = fastqs.toSorted { f -> f.name }.join(' ')
    def single_end = meta.single_end ? "true" : "false"
    def command = fastqs[0].getName().endsWith("gz") ? 'zcat' : 'cat'
    """
    # Check if on a Mac
    if [ \$(uname) == "Darwin" ] && [ "${command}" == "zcat" ]; then
        COMMAND="gunzip -c"
    else
        COMMAND="${command}"
    fi

    # Subset reads
    if [ ${single_end} == "true" ]; then 
        \${COMMAND} ${fastqs[0]} | head -n \$(expr ${subsample} \\* 4) | gzip -c > ${meta.id}.subset.fq.gz
        SUBSET_FILES="${meta.id}.subset.fq.gz"
    else
        READS=(${fastq_files})
        SUBSET_FILES=""
        for I in \$(seq 0 1 \$(expr \${#READS[*]} - 1)); do
            \${COMMAND} \${READS[\${I}]} | head -n \$(expr ${subsample} \\* 4) | gzip -c > ${meta.id}_\$(expr \${I} + 1)R.subset.fq.gz
            SUBSET_FILES="\${SUBSET_FILES} ${meta.id}_\$(expr \${I} + 1)R.subset.fq.gz"
        done
    fi

    # Extract genome IDs and index basenames
    awk '{
        if (NR == 1) {
            for (I=1;I<=NF;I++) {
                if (\$I == "species") SPECIES_INDEX=I;
                if (\$I == "genome") GENOME_INDEX=I;
            }
        } else {
            split(\$GENOME_INDEX,A,"/");
            printf "%s\\t%s\\n", \$SPECIES_INDEX, A[length(A)];
        }
    }' ${genomesheet} > genome_indices.tsv
    SPECIES=(\$(cut -f 1 genome_indices.tsv))
    GENOME_INDEX=(\$(cut -f 2 genome_indices.tsv))

    # Create file to hold results
    HEADER="sample\\texpected_species"
    for I in \$(seq 0 1 \$(expr \${#SPECIES[*]} - 1)); do
        HEADER="\${HEADER}\\t\${SPECIES[\${I}]}"
    done
    echo -e \${HEADER} > ${meta.id}.mapping_stats
    echo -e -n "${meta.id}\\t${meta.expected_species}" >> ${meta.id}.mapping_stats

    # For each species, map reads and determine % mapped
    for I in \$(seq 0 1 \$(expr \${#SPECIES[*]} - 1)); do
        bwa mem \\
            $args \\
            -t $task.cpus \\
            indices/\${GENOME_INDEX[\${I}]} \\
            \${SUBSET_FILES} \\
            | samtools sort $args2 --threads $task.cpus -o ${prefix}_\${SPECIES[\${I}]}.bam -
        
        samtools \\
            index \\
            -b \\
            --threads $task.cpus \\
            ${prefix}_\${SPECIES[\${I}]}.bam \\
            -o ${prefix}_\${SPECIES[\${I}]}.bam.bai

        samtools \\
            idxstats \\
            --threads ${task.cpus} \\
            ${prefix}_\${SPECIES[\${I}]}.bam \\
            > ${prefix}_\${SPECIES[\${I}]}.idxstats
        rm ${prefix}_\${SPECIES[\${I}]}.bam
        rm ${prefix}_\${SPECIES[\${I}]}.bam.bai

        # Pull mapping stats from idxstats
        awk '{
            # Skip the header line
            if (NR > 1) {
                # Count mapped reads
                MAPPED=MAPPED+\$3;
                # Count unmapped reads
                UNMAPPED=UNMAPPED+\$4;
            }
        } END {
            # Print the sample, species, and percent of mapped reads with a header line
            printf "\\t%f", MAPPED / (MAPPED + UNMAPPED);
        }' ${prefix}_\${SPECIES[\${I}]}.idxstats >> ${meta.id}.mapping_stats
        rm ${prefix}_\${SPECIES[\${I}]}.idxstats
    done
    echo "" >> ${meta.id}.mapping_stats
    """

    stub:
    """
    # Extract genome IDs and index basenames
    awk '{
        if (NR == 1) {
            for (I=1;I<=NF;I++) {
                if (\$I == "species") SPECIES_INDEX=I;
                if (\$I == "genome") GENOME_INDEX=I;
            }
        } else {
            split(\$GENOME_INDEX,A,"/");
            printf "%s\\t%s\\n", \$SPECIES_INDEX, A[length(A)];
        }
    }' ${genomesheet} > genome_indices.tsv
    SPECIES=(\$(cut -f 1 genome_indices.tsv))
    GENOME_INDEX=(\$(cut -f 2 genome_indices.tsv))

    # Create file to hold results
    HEADER="sample\\texpected_species"
    for I in \$(seq 0 1 \$(expr \${#SPECIES[*]} - 1)); do
        HEADER="\${HEADER}\\t\${SPECIES[\${I}]}"
    done
    echo -e \${HEADER} > ${meta.id}.mapping_stats
    """
}
