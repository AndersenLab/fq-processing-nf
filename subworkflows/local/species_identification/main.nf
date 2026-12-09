nextflow.enable.types = true

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT MODULES / SUBWORKFLOWS / FUNCTIONS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
include { SPECIES_MAPPING          } from '../../../modules/species_mapping'
include { COMPILE_SPECIES_STATS    } from '../../../modules/compile_species_stats'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    RUN MAIN WORKFLOW
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
record SampleRecord {
    meta: Map
    fastqs: List<Path>
}
record GenomeRecord {
    genome: String
    fasta: List<Path>
    index: List<Path>
}
record StatsRecord {
    stats: Path
    passed: Path
    failed: Path
}

workflow SPECIES_IDENTIFICATION {

    take:
    ch_genomesheet: Channel<Path>
    ch_trimmed: Channel<SampleRecord>
    ch_genomes: Channel<GenomeRecord>
    subsample: Value<Integer>
    min_mapping: Value<BigDecimal>

    main:
    ch_sample_genome = ch_trimmed
        .combine (
            ch_genomes
                .flatMap { row -> row.index }
                .collect()
        )
        .combine ( ch_genomesheet )
        .combine ( subsample )
        .map { row -> record (
                meta: row[0].meta,
                fastqs: row[0].fastqs,
                indices: row[1],
                genomesheet: row[2],
                subsample: row[3]
            )
        }
    
    ch_species_mapping = SPECIES_MAPPING (
        ch_sample_genome
    )
    
    ch_species_stats = ch_species_mapping
        .map { row -> row.stats }
        .collect ( )
        .map { row -> row.toList().toSorted() }

    ch_compiled_stats = COMPILE_SPECIES_STATS (
            ch_species_stats,
            min_mapping
        )

    ch_identified = ch_compiled_stats
        .flatMap { csv -> csv.passed.splitCsv ( ) }
        .map { row -> 
            record(
                id: row[0],
            )
        }
        .join (
            ch_trimmed.map { row -> record(
                id: row.meta.id,
                meta: row.meta,
                fastqs: row.fastqs
                )
            }, by: "id"
        )
        .map { row -> 
            record(
                meta: row.meta,
                fastqs: row.fastqs,
            )
        }

    ch_failed = ch_compiled_stats
        .flatMap { csv -> csv.passed.splitCsv (sep: "\t", header: true ) }
        .map { row -> 
            record(
                id: row['sample'],
            )
        }
        .join (
            ch_trimmed.map { row -> record(
                id: row.meta.id,
                meta: row.meta,
                fastqs: row.fastqs
                )
            }, by: "id"
        )
        .map { row -> 
            record(
                meta: row.meta,
                fastqs: row.fastqs,
            )
        }

    emit:
    species_stats: Value<StatsRecord> = ch_compiled_stats
    identified: Channel<SampleRecord>   = ch_identified
    failed: Channel<SampleRecord>   = ch_failed
}


/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    THE END
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
