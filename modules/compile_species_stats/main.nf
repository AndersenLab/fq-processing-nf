nextflow.enable.types = true

process COMPILE_SPECIES_STATS {
    label "local"
    maxRetries 0

    conda null
    container null

    input:
    stats: List<Path>
    min_mapping: BigDecimal
    
    stage:
    stageAs(stats, "stats/*")

    output:
    record(
        stats: file("species_mapping_stats.tsv"),
        passed: file("passed_samples.tsv"),
        failed: file("failed_samples.tsv"),
    )

    script:
    """
    awk -v MINMAPPING="${min_mapping}" '
    function insertion_sort(arr, keys) {
        # Populate 'keys' array with indices of 'arr'
        num_keys = 0
        for (idx in arr) {
            keys[++num_keys] = idx
        }

        # Perform insertion sort on 'keys'
        for (i = 2; i <= num_keys; i++) {
            key = keys[i]
            j = i - 1
            while (j > 0 && keys[j] > key) { # Adjust comparison for desired order
                keys[j+1] = keys[j]
                j--
            }
            keys[j+1] = key
        }
    }BEGIN{
        OFS="\\t";
    }{
        # save header
        if (NR == 1) {
            HEADER = \$0;
            split(HEADER,HEADER_ARR,"\\t");
        }
        # Ingest percent mapping for each sample-species combination, keyed by sample
        if (FNR > 1) {
            SAMPLES[\$1] = \$0;
        }
    } END {
        print HEADER > "species_mapping_stats.tsv"
        print "sample\\texpected_species\\tmapped_species\\t%mapping" > "failed_samples.tsv"
        # Sort by sample name
        insertion_sort(SAMPLES, SORTED);
        # For each sample, print a formatted row
        for (I=1; I<=length(SORTED); I++) {
            print SAMPLES[SORTED[I]] > "species_mapping_stats.tsv"
            split(SAMPLES[SORTED[I]],SCORES,"\\t");
            BEST_INDEX=3;
            BEST_SCORE=SCORES[BEST_INDEX];
            for (J=4;J<=length(SCORES);J++){
                if (SCORES[J] > BEST_SCORE) {
                    BEST_SCORE = SCORES[J];
                    BEST_INDEX = J;
                }
            }
            FAILED = "true";
            if (BEST_SCORE >= MINMAPPING) {
                if (SCORES[2] == HEADER_ARR[BEST_INDEX]) {
                    print SCORES[1] > "passed_samples.txt";
                    FAILED = "false";
                }
            }
            if (FAILED == "true") {
                printf "%s\\t%s\\t%s\\t%s\\n", SCORES[1], SCORES[2], HEADER_ARR[BEST_INDEX], SCORES[BEST_INDEX] > "failed_samples.tsv";
            }
        }
    }' stats/*
    """

    stub:
    """
    echo -e "SAMPLE\\tGENOME" > species_mapping_stats.tsv
    echo -e "strain\\tspecies\\t% mapping" > passed_samples.txt
    echo -e "strain\\tspecies\\t% mapping" > failed_samples.tsv
    """
}
