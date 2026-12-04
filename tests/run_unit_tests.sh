#!/usr/bin/env bash
# =========================================================
# Copyright 2026,  Nuno A. Fonseca (nuno dot fonseca at gmail dot com)
#
# Unit tests for MSI scripts and test harness.
# Runs standalone without requiring external bioinformatics tools.
# =========================================================

set -uo pipefail

PATH2SCRIPT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$PATH2SCRIPT/.." && pwd)

UNIT_FAILED=0
UNIT_TOTAL=0

run_unit_test() {
    local name=$1
    local fn=$2
    UNIT_TOTAL=$((UNIT_TOTAL + 1))
    local err_log
    err_log=$(mktemp)
    if "$fn" 2>"$err_log"; then
        echo "PASSED [unit] $name"
    else
        echo "FAILED [unit] $name"
        cat "$err_log" >&2
        UNIT_FAILED=$((UNIT_FAILED + 1))
    fi
    rm -f "$err_log"
}

# ---------------------------------------------------------
# Tests for tests/tests_aux.sh and tests/run_tests.sh
# ---------------------------------------------------------

# Bug 1: tests_aux.sh failed under `set -e` because `let num_failed=0` returns exit status 1.
test_aux_works_under_set_e() {
    bash -c "set -e; source \"$PATH2SCRIPT/tests_aux.sh\"; [ \"\$num_failed\" -eq 0 ] && [ \"\$num_tests\" -eq 0 ]"
}

# Bug 2: must_succeed re-executed a failing command a second time to display stderr.
test_must_succeed_runs_once_on_failure() {
    local counter_file
    counter_file=$(mktemp)
    echo 0 > "$counter_file"
    bash -c "
        source \"$PATH2SCRIPT/tests_aux.sh\"
        must_succeed 'c=\$(cat \"$counter_file\"); echo \$((c + 1)) > \"$counter_file\"; exit 1' >/dev/null 2>&1
    "
    local count
    count=$(cat "$counter_file")
    rm -f "$counter_file"
    if [ "$count" -ne 1 ]; then
        echo "Expected failing command to run once, but it ran $count times" >&2
        return 1
    fi
}

# Bug 3: tests/run_tests.sh had a tautological `zdiff -q file file` on t2.
test_run_tests_no_tautological_zdiff() {
    local bad_line
    bad_line=$(awk '
        /zdiff/ {
            for (i = 1; i <= NF; i++) {
                if ($i ~ /running\.stats\.tsv\.gz/ && $(i+1) ~ /running\.stats\.tsv\.gz/) {
                    a = $i; b = $(i+1)
                    gsub(/"/, "", a); gsub(/"/, "", b)
                    if (a == b) { print NR ": " $0 }
                }
            }
        }
    ' "$PATH2SCRIPT/run_tests.sh")
    if [ -n "$bad_line" ]; then
        echo "Found tautological zdiff comparing a file to itself: $bad_line" >&2
        return 1
    fi
}

# Bug 4: tests/run_tests.sh had a bare `exit` before `exit $num_failed`,
# causing it to exit 0 even when tests fail.
test_run_tests_exits_nonzero_on_failure() {
    # Check there is no bare `exit` (without argument) before the end of run_tests.sh
    if grep -Eq '^[[:space:]]*exit[[:space:]]*$' "$PATH2SCRIPT/run_tests.sh"; then
        echo "Found bare 'exit' in tests/run_tests.sh that masks test failures" >&2
        return 1
    fi
    # Also verify dynamically: run tests_aux.sh with a failing test and check exit logic
    local rc=0
    bash -c "
        source \"$PATH2SCRIPT/tests_aux.sh\"
        must_succeed 'false' >/dev/null 2>&1
        [ \"\$num_failed\" -gt 0 ]
    " || rc=$?
    return "$rc"
}

# Bug 5: tests/run_tests.sh evaluated $(zcat ...) prematurely in double quotes,
# so comparing two missing files evaluated `[ 0 == 0 ]` and falsely passed.
test_run_tests_no_premature_zcat_expansion() {
    if grep -Eq 'must_succeed[[:space:]]+"[^"]*\$\(zcat' "$PATH2SCRIPT/run_tests.sh"; then
        echo "Found unescaped \$(zcat ...) inside double-quoted must_succeed in tests/run_tests.sh" >&2
        return 1
    fi
}

run_unit_test "tests_aux.sh loads cleanly under set -e" test_aux_works_under_set_e
run_unit_test "must_succeed executes failing command only once" test_must_succeed_runs_once_on_failure
run_unit_test "run_tests.sh has no tautological zdiff" test_run_tests_no_tautological_zdiff
run_unit_test "run_tests.sh has no bare exit masking failures" test_run_tests_exits_nonzero_on_failure
run_unit_test "run_tests.sh defers zcat expansion inside must_succeed" test_run_tests_no_premature_zcat_expansion

# ---------------------------------------------------------
# Helper: create a stubbed bioinformatics bin dir for fast
# unit testing of scripts/msi without external tools
# ---------------------------------------------------------
make_msi_stub_env() {
    local stub_dir=$1
    mkdir -p "$stub_dir/bin" "$stub_dir/db"

    cat <<'EOF' > "$stub_dir/bin/fastq_info"
#!/usr/bin/env bash
echo "Number of reads: 2" >&2
echo "Quality encoding: 33" >&2
echo "Quality encoding range: 33 73" >&2
echo "Read length: 100 100 100" >&2
EOF

    cat <<'EOF' > "$stub_dir/bin/fastqc"
#!/usr/bin/env bash
exit 0
EOF

    cat <<'EOF' > "$stub_dir/bin/cutadapt"
#!/usr/bin/env bash
out=""
infile=""
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2;;
        -q|-m|-M|-g|-y|-e|--cores) shift 2;;
        --fasta) shift;;
        *) infile="$1"; shift;;
    esac
done
if [[ "$out" == *.gz ]]; then
    cp "$infile" "$out"
else
    cp "$infile" "$out"
fi
EOF

    cat <<'EOF' > "$stub_dir/bin/isONclust"
#!/usr/bin/env bash
outfolder=""
while [ $# -gt 0 ]; do
    case "$1" in
        --outfolder) outfolder="$2"; shift 2;;
        --fastq|--t|--mapped_threshold|--aligned_threshold) shift 2;;
        --ont) shift;;
        --version) echo "isONclust 0.0.6.1"; exit 0;;
        *) shift;;
    esac
done
mkdir -p "$outfolder"
printf "0\tread1\n0\tread2\n" > "$outfolder/final_clusters.tsv"
printf "0\tread1\tACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\tIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n" > "$outfolder/final_cluster_origins.tsv"
printf "@read1\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n@read2\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n" > "$outfolder/sorted.fastq"
EOF

    cat <<'EOF' > "$stub_dir/bin/minimap2"
#!/usr/bin/env bash
printf "@HD\tVN:1.6\n"
EOF

    cat <<'EOF' > "$stub_dir/bin/racon"
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then echo "v1.5.0"; exit 0; fi
if [ "${STUB_RACON_MODE:-ok}" = "fail" ]; then
    exit 1
elif [ "${STUB_RACON_MODE:-ok}" = "empty" ]; then
    exit 0
fi
printf ">read1:size=2\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n"
EOF

    cat <<'EOF' > "$stub_dir/bin/cd-hit"
#!/usr/bin/env bash
echo "CD-HIT version 4.8.1 (built)"
EOF

    cat <<'EOF' > "$stub_dir/bin/cd-hit-est"
#!/usr/bin/env bash
in=""
out=""
while [ $# -gt 0 ]; do
    case "$1" in
        -i) in="$2"; shift 2;;
        -o) out="$2"; shift 2;;
        *) shift;;
    esac
done
cp "$in" "$out"
hdr=$(grep "^>" "$in" | head -n 1 | sed 's/^>//')
printf ">Cluster 0\n0\t40nt, >%s... *\n" "$hdr" > "${out}.clstr"
EOF

    cat <<'EOF' > "$stub_dir/bin/clstr_sort_by.pl"
#!/usr/bin/env perl
while (<STDIN>) { print; }
EOF

    cat <<'EOF' > "$stub_dir/bin/clstr2tree.pl"
#!/usr/bin/env perl
print "()\n";
EOF

    cat <<'EOF' > "$stub_dir/bin/revseq"
#!/usr/bin/env bash
echo ">rev"
echo "ACGT"
EOF

    cat <<'EOF' > "$stub_dir/bin/metabinkit_blast"
#!/usr/bin/env bash
echo "$*" > "${STUB_LOG_DIR}/blast_args.txt"
out=""
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2;;
        *) shift;;
    esac
done
touch "$out"
EOF

    cat <<'EOF' > "$stub_dir/bin/metabin"
#!/usr/bin/env bash
echo "$*" > "${STUB_LOG_DIR}/metabin_args.txt"
out=""
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2;;
        *) shift;;
    esac
done
printf "qseqid\tK\tP\tC\tO\tF\tG\tS\n" > "${out}.tsv"
EOF

    cat <<'EOF' > "$stub_dir/bin/taxonkit"
#!/usr/bin/env bash
cat
EOF

    chmod +x "$stub_dir/bin/"*
}

make_stub_fastq() {
    local fq_gz=$1
    printf "@read1\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n@read2\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n" | gzip -c > "$fq_gz"
}

# ---------------------------------------------------------
# Phase 1 Bug Tests
# ---------------------------------------------------------

# Bug: CLI flags -B and -E were silently ignored in scripts/msi.
test_msi_cli_B_and_E_flags() {
    local tmp
    tmp=$(mktemp -d)
    make_msi_stub_env "$tmp"
    mkdir -p "$tmp/in" "$tmp/logs"
    make_stub_fastq "$tmp/in/barcode31.fastq.gz"
    touch "$tmp/db/testdb.ndb"

    PATH="$REPO_ROOT/scripts:$tmp/bin:$PATH" MSI_DIR="$tmp" STUB_LOG_DIR="$tmp/logs" \
        msi -i "$tmp/in" -o "$tmp/out" -I "$REPO_ROOT/tests/metadata/metadata2.tsv" \
            -b "$tmp/db/testdb" -B 85 -E 1e-5 >/dev/null 2>&1 || { rm -rf "$tmp"; return 1; }

    local args
    args=$(cat "$tmp/logs/blast_args.txt")
    rm -rf "$tmp"
    echo "$args" | grep -q -- "-I 85" || { echo "Expected -I 85 in blast args, got: $args" >&2; return 1; }
    echo "$args" | grep -q -- "-e 1e-5" || { echo "Expected -e 1e-5 in blast args, got: $args" >&2; return 1; }
}

# Bug: -taxids_blacklist_files= stray '=' prevented mapping to -N.
test_msi_taxids_blacklist_files_flag() {
    local tmp
    tmp=$(mktemp -d)
    make_msi_stub_env "$tmp"
    mkdir -p "$tmp/in" "$tmp/logs"
    make_stub_fastq "$tmp/in/barcode31.fastq.gz"
    touch "$tmp/db/testdb.ndb"
    cat <<EOF > "$tmp/test.cfg"
blast_taxids_blacklist_files="$tmp/bl.txt"
EOF

    PATH="$REPO_ROOT/scripts:$tmp/bin:$PATH" MSI_DIR="$tmp" STUB_LOG_DIR="$tmp/logs" \
        msi -i "$tmp/in" -o "$tmp/out" -I "$REPO_ROOT/tests/metadata/metadata2.tsv" \
            -b "$tmp/db/testdb" -c "$tmp/test.cfg" >/dev/null 2>&1 || { rm -rf "$tmp"; return 1; }

    local args
    args=$(cat "$tmp/logs/blast_args.txt")
    rm -rf "$tmp"
    echo "$args" | grep -q -- "-N $tmp/bl.txt" || { echo "Expected -N $tmp/bl.txt in blast args, got: $args" >&2; return 1; }
}

# Bug: unanchored get_all_params_tool / get_params_tool matched partial/decoy vars.
test_msi_params_anchored_matching() {
    local tmp
    tmp=$(mktemp -d)
    make_msi_stub_env "$tmp"
    mkdir -p "$tmp/in" "$tmp/logs"
    make_stub_fastq "$tmp/in/barcode31.fastq.gz"
    touch "$tmp/db/testdb.ndb"
    cat <<'EOF' > "$tmp/test.cfg"
mbk_SpeciesExtra=999
DECOY_mbk_Species=888
EOF

    PATH="$REPO_ROOT/scripts:$tmp/bin:$PATH" MSI_DIR="$tmp" STUB_LOG_DIR="$tmp/logs" \
        msi -i "$tmp/in" -o "$tmp/out" -I "$REPO_ROOT/tests/metadata/metadata2.tsv" \
            -b "$tmp/db/testdb" -c "$tmp/test.cfg" >/dev/null 2>&1 || { rm -rf "$tmp"; return 1; }

    local args
    args=$(cat "$tmp/logs/metabin_args.txt")
    rm -rf "$tmp"
    if echo "$args" | grep -q "SpeciesExtra"; then
        echo "Unintended substring match SpeciesExtra passed to metabin: $args" >&2
        return 1
    fi
    if echo "$args" | grep -q "888"; then
        echo "Unintended decoy var DECOY_mbk_Species passed to metabin: $args" >&2
        return 1
    fi
}

# Bug: running msi without -I (metadata file) crashed because $CENTROIDS was never created.
test_msi_without_metadata_succeeds() {
    local tmp
    tmp=$(mktemp -d)
    make_msi_stub_env "$tmp"
    mkdir -p "$tmp/in" "$tmp/logs"
    make_stub_fastq "$tmp/in/sampleA.fastq.gz"

    PATH="$REPO_ROOT/scripts:$tmp/bin:$PATH" MSI_DIR="$tmp" STUB_LOG_DIR="$tmp/logs" \
        msi -i "$tmp/in" -o "$tmp/out" -S >/dev/null 2>&1 || { rm -rf "$tmp"; return 1; }

    [ -s "$tmp/out/sampleA/sampleA.centroids.fasta" ] || { echo "Missing centroids.fasta without -I" >&2; rm -rf "$tmp"; return 1; }
    [ -s "$tmp/out/results.fasta.gz" ] || { echo "Missing results.fasta.gz without -I" >&2; rm -rf "$tmp"; return 1; }
    local nreads
    nreads=$(zcat "$tmp/out/running.stats.tsv.gz" | awk '$2=="total_num_reads_in_centroids"{print $3}')
    rm -rf "$tmp"
    [ "$nreads" = "2" ] || { echo "Expected total_num_reads_in_centroids=2, got: $nreads" >&2; return 1; }
}

# Bug: PRIMER_SET=NONE stripped 'size=' from FASTA headers, breaking read count stats.
test_msi_primer_set_none_preserves_size() {
    local tmp
    tmp=$(mktemp -d)
    make_msi_stub_env "$tmp"
    mkdir -p "$tmp/in" "$tmp/logs"
    make_stub_fastq "$tmp/in/sampleN.fastq.gz"
    printf "barcode_name\tsample_id\tss_sample_id\tprimer_set\tprimer_f\tprimer_r\tmin_length\tmax_length\ttarget_gene\n" > "$tmp/meta.tsv"
    printf "sampleN\tsampleN\tsampleN\tNONE\t\t\t40\t1000\t16S\n" >> "$tmp/meta.tsv"

    PATH="$REPO_ROOT/scripts:$tmp/bin:$PATH" MSI_DIR="$tmp" STUB_LOG_DIR="$tmp/logs" \
        msi -i "$tmp/in" -o "$tmp/out" -I "$tmp/meta.tsv" -S >/dev/null 2>&1 || { rm -rf "$tmp"; return 1; }

    grep -q "size=2:adapter=none:" "$tmp/out/sampleN/sampleN.centroids.fasta" || {
        echo "Expected size=2:adapter=none: in header, got: $(head -n 1 "$tmp/out/sampleN/sampleN.centroids.fasta")" >&2
        rm -rf "$tmp"
        return 1
    }
    local nreads
    nreads=$(zcat "$tmp/out/running.stats.tsv.gz" | awk '$2=="total_num_reads_in_centroids"{print $3}')
    rm -rf "$tmp"
    [ "$nreads" = "2" ] || { echo "Expected total_num_reads_in_centroids=2, got: $nreads" >&2; return 1; }
}

# Bug: racon failure or empty output broke polish_sequences instead of falling back.
test_msi_racon_failure_and_empty_fallback() {
    local tmp
    tmp=$(mktemp -d)
    make_msi_stub_env "$tmp"
    mkdir -p "$tmp/in" "$tmp/logs"
    make_stub_fastq "$tmp/in/sampleR.fastq.gz"

    # Case 1: racon exits non-zero
    PATH="$REPO_ROOT/scripts:$tmp/bin:$PATH" MSI_DIR="$tmp" STUB_LOG_DIR="$tmp/logs" STUB_RACON_MODE="fail" \
        msi -i "$tmp/in" -o "$tmp/out_fail" -S >/dev/null 2>&1 || { echo "msi failed when racon exited 1" >&2; rm -rf "$tmp"; return 1; }
    [ -s "$tmp/out_fail/sampleR/sampleR.centroids.fasta" ] || { echo "Empty centroids on racon fail" >&2; rm -rf "$tmp"; return 1; }

    # Case 2: racon exits 0 with empty output
    PATH="$REPO_ROOT/scripts:$tmp/bin:$PATH" MSI_DIR="$tmp" STUB_LOG_DIR="$tmp/logs" STUB_RACON_MODE="empty" \
        msi -i "$tmp/in" -o "$tmp/out_empty" -S >/dev/null 2>&1 || { echo "msi failed when racon produced empty output" >&2; rm -rf "$tmp"; return 1; }
    [ -s "$tmp/out_empty/sampleR/sampleR.centroids.fasta" ] || { echo "Empty centroids on racon empty output" >&2; rm -rf "$tmp"; return 1; }

    rm -rf "$tmp"
}

# Bug: dead FQ_FILE_F2 block called msi_fastq_stats.sh on a non-existent .f2.fastq.gz file.
test_msi_no_dead_f2_stats_call() {
    if grep -q "FQ_FILE_F2" "$REPO_ROOT/scripts/msi"; then
        echo "Dead FQ_FILE_F2 reference still present in scripts/msi" >&2
        return 1
    fi
    if grep -q '\$(file_in_metadata_file' "$REPO_ROOT/scripts/msi"; then
        echo "Command substitution around file_in_metadata_file still present in scripts/msi" >&2
        return 1
    fi
}

# Bug: load_metadata checked $1 (metadata file) instead of $2 (fastq filename) for unclassified.fastq.gz.
test_load_metadata_skips_unclassified_arg2() {
    bash -c "
        source \"$REPO_ROOT/scripts/msi_shared.sh\"
        load_metadata \"$REPO_ROOT/tests/metadata/metadata2.tsv\" unclassified.fastq.gz
        if [ -n \"\${MD[PRIMER_SET]:-}\" ] || [ -n \"\${MDP_PRIMER_SET:-}\" ]; then
            echo 'load_metadata did not skip unclassified.fastq.gz' >&2
            exit 1
        fi
    "
}

# Bug: msi_clustr_add_size.pl had bareword `nmembers` (missing $) on line 99.
test_clustr_add_size_perl_strict_and_behavior() {
    local warn_out
    warn_out=$(perl -cw "$REPO_ROOT/scripts/msi_clustr_add_size.pl" 2>&1)
    if echo "$warn_out" | grep -q "Unquoted string"; then
        echo "Perl warning in msi_clustr_add_size.pl: $warn_out" >&2
        return 1
    fi
    local tmp
    tmp=$(mktemp -d)
    printf ">seq1:size=3\nACGTACGT\n>seq2:size=1\nTTTTAAAA\n" > "$tmp/in.fa"
    printf ">Cluster 0\n0\t8nt, >seq1:size=3... *\n1\t8nt, >seq3:size=4... at 99%%\n>Cluster 1\n0\t8nt, >seq2:size=1... *\n" > "$tmp/in.clstr"

    local out
    out=$("$REPO_ROOT/scripts/msi_clustr_add_size.pl" "$tmp/in.fa" "$tmp/in.clstr" 2 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | grep -q "^>seq1:size=3:.*members=2:size=7$" || { echo "Unexpected output: $out" >&2; return 1; }
    if echo "$out" | grep -q "seq2"; then
        echo "seq2 should have been filtered out by min_nreads=2: $out" >&2
        return 1
    fi
}

# Bug: msi_cluster2reads called perror/pinfo without sourcing msi_shared.sh.
test_msi_cluster2reads_sources_shared() {
    local out rc=0
    out=$("$REPO_ROOT/scripts/msi_cluster2reads" -c /nonexistent_msi_conf_file 2>&1) || rc=$?
    [ "$rc" -ne 0 ] || { echo "Expected non-zero exit for missing config" >&2; return 1; }
    if echo "$out" | grep -q "perror: command not found"; then
        echo "msi_cluster2reads failed with undefined perror: $out" >&2
        return 1
    fi
    echo "$out" | grep -q "==ERROR:" || { echo "Expected ==ERROR: message, got: $out" >&2; return 1; }
}

# Bug: msi_rename_columns.sh failed on uncompressed TSV and broke when EXPERIMENT_ID defaulted to '.'.
test_msi_rename_columns_plain_tsv_and_default_exp() {
    local tmp
    tmp=$(mktemp -d)
    printf "sample\tvalue\nbarcode31\t10\nbarcode43\t20\n" > "$tmp/in.tsv"
    local out
    out=$("$REPO_ROOT/scripts/msi_rename_columns.sh" -i "$tmp/in.tsv" -I "$REPO_ROOT/tests/metadata/metadata2.tsv" -O barcode_name -N ss_sample_id 2>/dev/null)
    rm -rf "$tmp"
    echo "$out" | grep -q "Mussels-ITD5-A-VENE-RUN7" || { echo "Expected renamed barcode31 row, got: $out" >&2; return 1; }
    echo "$out" | grep -q "Mussels-ITD7-A-VENE-RUN7" || { echo "Expected renamed barcode43 row, got: $out" >&2; return 1; }
}

# Bug: msi_display_report getopts omitted -d even though case handled d).
test_msi_display_report_accepts_d_flag() {
    local out rc=0
    out=$("$REPO_ROOT/scripts/msi_display_report" -d -h 2>&1) || rc=$?
    [ "$rc" -eq 0 ] || { echo "msi_display_report -d -h exited $rc: $out" >&2; return 1; }
    if echo "$out" | grep -qi "illegal option"; then
        echo "msi_display_report rejected -d: $out" >&2
        return 1
    fi
}

# Bug: template/dashboard.Rmd dropped 6 columns instead of 5 (losing first sample),
# mixed data/data2, and plotted reads.classified instead of species.level.
test_dashboard_rmd_fixes() {
    if grep -q -- '-c(1,2,3,4,5,6)' "$REPO_ROOT/template/dashboard.Rmd"; then
        echo "dashboard.Rmd still drops columns 1:6 (losing first sample)" >&2
        return 1
    fi
    if grep -q 'paste(data\$kingdom,data\$order,data2\$family' "$REPO_ROOT/template/dashboard.Rmd"; then
        echo "dashboard.Rmd still mixes uncleaned data\$kingdom/order with data2" >&2
        return 1
    fi
    if grep -q 'x = ~reads\.classified.*# Reads classified at species level' "$REPO_ROOT/template/dashboard.Rmd"; then
        echo "dashboard.Rmd still plots reads.classified under species-level label" >&2
        return 1
    fi
}

# Bug: lib/R/lca.R hardcoded ":NA-" ignoring sep, and test_lca() ignored remove.trailing.nas/normalize.entries.
test_lca_r_sep_and_options() {
    if ! command -v Rscript >/dev/null 2>&1; then
        return 0
    fi
    Rscript -e "
        source(\"$REPO_ROOT/lib/R/lca.R\")
        stopifnot(isTRUE(test_lca()))
        stopifnot(identical(lca(c('a;b', 'a;c'), sep=';'), 'a'))
        stopifnot(identical(lca(c('a;b', 'a;b'), sep=';'), 'a;b'))
        stopifnot(is.na(lca(c('a', 'b'), sep=';')))
        stopifnot(identical(lca(c('a;b;NA', 'a;b'), sep=';', remove.trailing.nas=TRUE), 'a;b'))
        stopifnot(identical(lca(c('1:2:NA:NA', '1:2'), remove.trailing.nas=TRUE), '1:2'))
        stopifnot(identical(lca(c('1:2:sp1', '1:2:sp2'), normalize.entries=TRUE), '1:2:sp'))
    " >/dev/null
}

run_unit_test "msi passes -B and -E flags to BLAST" test_msi_cli_B_and_E_flags
run_unit_test "msi maps blast_taxids_blacklist_files to -N" test_msi_taxids_blacklist_files_flag
run_unit_test "msi anchors tool parameter matching" test_msi_params_anchored_matching
run_unit_test "msi succeeds without -I metadata file" test_msi_without_metadata_succeeds
run_unit_test "msi preserves size= when PRIMER_SET=NONE" test_msi_primer_set_none_preserves_size
run_unit_test "msi falls back cleanly when racon fails or outputs empty" test_msi_racon_failure_and_empty_fallback
run_unit_test "msi has no dead FQ_FILE_F2 or \$(file_in_metadata_file)" test_msi_no_dead_f2_stats_call
run_unit_test "load_metadata skips unclassified.fastq.gz via arg 2" test_load_metadata_skips_unclassified_arg2
run_unit_test "msi_clustr_add_size.pl has no bareword warning and filters cleanly" test_clustr_add_size_perl_strict_and_behavior
run_unit_test "msi_cluster2reads sources msi_shared.sh" test_msi_cluster2reads_sources_shared
run_unit_test "msi_rename_columns.sh handles plain TSV and default EXPERIMENT_ID" test_msi_rename_columns_plain_tsv_and_default_exp
run_unit_test "msi_display_report accepts -d flag" test_msi_display_report_accepts_d_flag
run_unit_test "dashboard.Rmd fixes column drop, data2, and species.level plot" test_dashboard_rmd_fixes
run_unit_test "lib/R/lca.R respects sep and forwards test_lca options" test_lca_r_sep_and_options

# Bug: polish_sequences used unanchored `grep -f ... -F -A 3` so read1 matched read10.
test_msi_polish_exact_read_id_matching() {
    local tmp
    tmp=$(mktemp -d)
    make_msi_stub_env "$tmp"
    mkdir -p "$tmp/in" "$tmp/logs"
    make_stub_fastq "$tmp/in/sampleP.fastq.gz"

    cat <<'EOF' > "$tmp/bin/isONclust"
#!/usr/bin/env bash
outfolder=""
while [ $# -gt 0 ]; do
    case "$1" in
        --outfolder) outfolder="$2"; shift 2;;
        --fastq|--t|--mapped_threshold|--aligned_threshold) shift 2;;
        --ont) shift;;
        --version) echo "isONclust 0.0.6.1"; exit 0;;
        *) shift;;
    esac
done
mkdir -p "$outfolder"
printf "0\tread1\n0\tread2\n1\tread10\n1\tread11\n" > "$outfolder/final_clusters.tsv"
printf "0\tread1\tACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\tIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n" > "$outfolder/final_cluster_origins.tsv"
printf "1\tread10\tTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT\tIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n" >> "$outfolder/final_cluster_origins.tsv"
printf "@read1\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n@read2\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n@read10\nTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n@read11\nTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n" > "$outfolder/sorted.fastq"
EOF
    chmod +x "$tmp/bin/isONclust"

    PATH="$REPO_ROOT/scripts:$tmp/bin:$PATH" MSI_DIR="$tmp" STUB_LOG_DIR="$tmp/logs" \
        msi -i "$tmp/in" -o "$tmp/out" -S >/dev/null 2>"$tmp/err.log" || { cat "$tmp/err.log" >&2; rm -rf "$tmp"; return 1; }

    local seqs_fq="$tmp/out/sampleP/sampleP-isonclust/0.seqs.fastq"
    if [ ! -s "$seqs_fq" ]; then
        echo "Missing $seqs_fq" >&2
        rm -rf "$tmp"
        return 1
    fi
    if grep -q "^@read10" "$seqs_fq"; then
        echo "PREFIX_LEAK: read10 leaked into $seqs_fq" >&2
        rm -rf "$tmp"
        return 1
    fi
    rm -rf "$tmp"
}

# Bug: CD-HIT representative extraction used `grep -A 1 -F -f`, causing prefix collisions
# (read1 matching read10) and silently truncating multi-line FASTA sequences.
test_msi_cdhit_exact_id_and_multiline_fasta() {
    local tmp
    tmp=$(mktemp -d)
    make_msi_stub_env "$tmp"
    mkdir -p "$tmp/in" "$tmp/logs"
    make_stub_fastq "$tmp/in/sampleM.fastq.gz"

    cat <<'EOF' > "$tmp/bin/isONclust"
#!/usr/bin/env bash
outfolder=""
while [ $# -gt 0 ]; do
    case "$1" in
        --outfolder) outfolder="$2"; shift 2;;
        --fastq|--t|--mapped_threshold|--aligned_threshold) shift 2;;
        --ont) shift;;
        --version) echo "isONclust 0.0.6.1"; exit 0;;
        *) shift;;
    esac
done
mkdir -p "$outfolder"
printf "0\tread1\n0\tread2\n1\tread10\n1\tread11\n" > "$outfolder/final_clusters.tsv"
printf "0\tread1\tACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\tIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n" > "$outfolder/final_cluster_origins.tsv"
printf "1\tread10\tTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT\tIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n" >> "$outfolder/final_cluster_origins.tsv"
printf "@read1\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n@read2\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n@read10\nTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n@read11\nTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT\n+\nIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIII\n" > "$outfolder/sorted.fastq"
EOF

    # Stub racon outputs a wrapped 2-line FASTA sequence (80bp total)
    cat <<'EOF' > "$tmp/bin/racon"
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then echo "v1.5.0"; exit 0; fi
target="$3"
hdr=$(head -n 1 "$target" | sed 's/^@/>/')
printf "%s\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\nTGCATGCATGCATGCATGCATGCATGCATGCATGCATGCA\n" "$hdr"
EOF

    # Stub cd-hit-est merges read10 into read1's cluster (only read1 is representative '*')
    cat <<'EOF' > "$tmp/bin/cd-hit-est"
#!/usr/bin/env bash
in=""
out=""
while [ $# -gt 0 ]; do
    case "$1" in
        -i) in="$2"; shift 2;;
        -o) out="$2"; shift 2;;
        *) shift;;
    esac
done
printf ">read1:size=2\nACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n" > "$out"
printf ">Cluster 0\n0\t80nt, >read1:size=2... *\n1\t80nt, >read10:size=2... at 99%%\n" > "${out}.clstr"
EOF
    chmod +x "$tmp/bin/isONclust" "$tmp/bin/racon" "$tmp/bin/cd-hit-est"

    PATH="$REPO_ROOT/scripts:$tmp/bin:$PATH" MSI_DIR="$tmp" STUB_LOG_DIR="$tmp/logs" \
        msi -i "$tmp/in" -o "$tmp/out" -S >/dev/null 2>"$tmp/err.log" || { cat "$tmp/err.log" >&2; rm -rf "$tmp"; return 1; }

    local fa="$tmp/out/sampleM/sampleM.centroids.fasta"
    if grep -q "read10" "$fa"; then
        echo "Prefix collision: non-representative read10 included in $fa" >&2
        cat "$fa" >&2
        rm -rf "$tmp"
        return 1
    fi
    if ! grep -q "ACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTTGCATGCATGCATGCATGCATGCATGCATGCATGCATGCA" "$fa"; then
        echo "Multi-line FASTA sequence was truncated in $fa" >&2
        cat "$fa" >&2
        rm -rf "$tmp"
        return 1
    fi
    rm -rf "$tmp"
}

run_unit_test "msi polish_sequences uses exact read ID matching (no prefix leak)" test_msi_polish_exact_read_id_matching
run_unit_test "msi CD-HIT extraction uses exact IDs and preserves multi-line FASTA" test_msi_cdhit_exact_id_and_multiline_fasta

echo "Unit tests failed: $UNIT_FAILED / $UNIT_TOTAL"
if [ "$UNIT_FAILED" -ne 0 ]; then
    exit 1
fi
exit 0
