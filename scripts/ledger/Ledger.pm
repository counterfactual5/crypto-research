package Ledger;
# The only writer of the research ledger: the run directory, its tables and its seal live here.
# The seal is "v2:<sha256>" over run.id, question.txt and every *.tsv of the run (series/ included) in a
# fixed order (run.id, question.txt, sorted root tables, sorted series tables), each file hashed as
# "[name]" + byte length + ":" + bytes, so a swap of two files cannot cancel out. Every command reseals
# once, through a temp file plus rename. The caller holds the lock; this module does no locking.
use strict;
use warnings;
use Digest::SHA ();
use Exporter qw(import);
our @EXPORT_OK = qw(
    alloc_run_id create_run seal_status reseal read_tsv write_atomic
    table_get table_upsert state_get state_set facts_rows facts_upsert series_store
    claims_rows claims_append claims_pad claims_import_verify
    judgments_rows judgments_append judgments_set_state
    narrative_rows narrative_set
    peers_rows peers_append
    risks_rows risks_write sources_rows sources_append
    utc_now utc_from_epoch
    numbers_in_prose fact_number checkable_sentences orphan_text_numbers
);

sub read_tsv { # <path> -> ([fields], ...); a missing file is an empty table (an empty list, so that a
    # list assignment gets no rows, not one row with an empty arrayref)
    my ($path) = @_;
    open my $h, '<', $path or return ();
    my @rows;
    while (my $l = <$h>) {
        chomp $l;
        next if $l eq '';
        push @rows, [split /\t/, $l, -1];
    }
    close $h;
    return @rows;
}

sub write_atomic { # <path> <content>: whole file through a temp sibling, then rename
    my ($path, $content) = @_;
    my $tmp = "$path.tmp.$$";
    open my $h, '>', $tmp or die "ledger: cannot write $tmp: $!\n";
    print {$h} $content or die "ledger: cannot write $tmp: $!\n";
    close $h or die "ledger: cannot close $tmp: $!\n";
    rename $tmp, $path or die "ledger: cannot publish $path: $!\n";
    return 1;
}

sub utc_now {
    my @t = gmtime(time());
    return sprintf('%04d-%02d-%02dT%02d:%02d:%02dZ', $t[5] + 1900, $t[4] + 1, $t[3], $t[2], $t[1], $t[0]);
}

sub utc_from_epoch { # <epoch seconds> -> the same moment as an UTC timestamp
    my ($s) = @_;
    return utc_now() unless defined $s && $s =~ /\A-?[0-9]+\z/;
    my @t = gmtime($s);
    return sprintf('%04d-%02d-%02dT%02d:%02d:%02dZ', $t[5] + 1900, $t[4] + 1, $t[3], $t[2], $t[1], $t[0]);
}

sub _tsv_names { # <run dir> -> every table file of the run, relative paths, fixed order
    my ($run) = @_;
    my (@root, @series);
    opendir my $d, $run or die "ledger: cannot list $run: $!\n";
    for my $n (readdir $d) {
        next if $n =~ /\A\./;
        push @root, $n if $n =~ /\.tsv\z/;
    }
    closedir $d;
    if (-d "$run/series") {
        opendir my $d2, "$run/series" or die "ledger: cannot list $run/series: $!\n";
        for my $n (readdir $d2) {
            next if $n =~ /\A\./;
            push @series, "series/$n" if $n =~ /\.tsv\z/;
        }
        closedir $d2;
    }
    return ('run.id', 'question.txt', sort(@root), sort(@series));
}

sub digest { # <run dir> -> the seal of the files as they are now
    my ($run) = @_;
    my $m = Digest::SHA->new(256);
    for my $f (_tsv_names($run)) {
        open my $h, '<', "$run/$f" or die "ledger: cannot read $run/$f: $!\n";
        $m->add("[$f]");
        binmode $h;
        my $t = do { local $/; <$h> // '' };
        close $h;
        $m->add(length($t) . ':', $t);
    }
    return 'v2:' . $m->hexdigest;
}

sub seal_status { # <run dir> -> ok | tamper | none
    my ($run) = @_;
    return 'none' unless -f "$run/seal" && -f "$run/run.id" && -f "$run/question.txt";
    open my $h, '<', "$run/seal" or die "ledger: cannot read $run/seal: $!\n";
    chomp(my $key = <$h> // '');
    close $h;
    return 'tamper' unless $key =~ /\Av2:[0-9a-f]{64}\z/;
    return digest($run) eq $key ? 'ok' : 'tamper';
}

sub reseal { # <run dir>: the seal of the files as they are now, published atomically
    my ($run) = @_;
    write_atomic("$run/seal", digest($run) . "\n");
    return 1;
}

sub alloc_run_id { # <home> -> r<NNN>-<yyyymmdd>, NNN = highest existing + 1, never reused:
    # the high-water mark lives in <home>/.seq so a deleted run cannot give its number back.
    # The caller holds the home lock while allocating.
    my ($home) = @_;
    my $max = 0;
    opendir my $d, $home or die "ledger: cannot list $home: $!\n";
    for my $n (readdir $d) {
        $max = $1 if $n =~ /\Ar([0-9]{3})-[0-9]{8}\z/ && $1 > $max;
    }
    closedir $d;
    my $seq = 0;
    if (open my $h, '<', "$home/.seq") {
        chomp(my $v = <$h> // '');
        close $h;
        $seq = $v if $v =~ /\A[0-9]+\z/;
    }
    my $n = $seq > $max ? $seq : $max;
    my @t = gmtime(time());
    my $id = sprintf('r%03d-%04d%02d%02d', $n + 1, $t[5] + 1900, $t[4] + 1, $t[3]);
    write_atomic("$home/.seq", ($n + 1) . "\n");
    return $id;
}

sub create_run { # <home> <question> <ticker> -> the run id; writes run.id, question.txt, state.tsv,
    # scope.tsv (the ticker row) and seals once. The caller holds the home lock.
    my ($home, $question, $ticker) = @_;
    my $id = alloc_run_id($home);
    my $run = "$home/$id";
    mkdir $run or die "ledger: cannot create $run: $!\n";
    write_atomic("$run/run.id", "$id\n");
    write_atomic("$run/question.txt", "$question\n");
    write_atomic("$run/state.tsv", "scope\ttodo\nmarket\ttodo\nfundamentals\ttodo\n");
    write_atomic("$run/scope.tsv", "ticker\t$ticker\tinit --asset $ticker\n");
    reseal($run);
    return $id;
}

sub table_get { # <run dir> <table file> <key> -> the value of the key's first row, undef when absent
    my ($run, $table, $key) = @_;
    for my $r (read_tsv("$run/$table")) {
        return $r->[1] if defined $r->[0] && $r->[0] eq $key;
    }
    return undef;
}

sub table_upsert { # <run dir> <table file> [row, ...]: rows with an existing first field replace that
    # row in place, the rest are appended
    my ($run, $table, @new) = @_;
    my @rows = read_tsv("$run/$table");
    for my $r (@new) {
        my $done = 0;
        for my $i (0 .. $#rows) {
            if ($rows[$i][0] eq $r->[0]) { $rows[$i] = [@$r]; $done = 1; last }
        }
        push @rows, [@$r] unless $done;
    }
    write_atomic("$run/$table", join('', map { join("\t", @$_) . "\n" } @rows));
    # a fact that carries a value from a named provider puts its endpoint into sources.tsv (once per
    # provider and endpoint); a 测算 row and an n.d. row are nobody's source (docs/design/pipeline.md
    # §1). The hook sits here because every writer of facts.tsv comes through this sub
    if ($table eq 'facts.tsv') {
        my @src = grep { defined } map { _source_of_fact($_) } @new;
        sources_append($run, @src) if @src;
    }
    return scalar @rows;
}

sub _source_of_fact { # a facts.tsv row -> the sources.tsv row it stands for (6 fields), nothing for a
    # 测算 row, an n.d. row or a row without an endpoint. The endpoint is kept without its query string:
    # the same interface asked for another id is still one source
    my ($r) = @_;
    return unless defined $r->[1] && $r->[1] ne 'n.d.' && ($r->[3] // '') ne '' && ($r->[3] // '') ne '测算';
    my $endpoint = $r->[4] // '';
    $endpoint =~ s/\?.*\z//;
    return if $endpoint eq '' || $endpoint eq '-';
    my $retrieved = substr($r->[5] // '', 0, 10);
    $retrieved = '-' unless $retrieved =~ /\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/;
    return ['一手', $r->[3], $endpoint, '-', $retrieved, '-'];
}

sub state_get { my ($run, $key) = @_; return table_get($run, 'state.tsv', $key) }

sub state_set { # <run dir> <key> <value>
    my ($run, $key, $value) = @_;
    return table_upsert($run, 'state.tsv', [$key, $value]);
}

sub facts_rows { # <run dir> -> every facts.tsv row
    my ($run) = @_;
    return read_tsv("$run/facts.tsv");
}

sub facts_upsert { # <run dir> [row of 8 fields, ...]: keyed by the first field
    my ($run, @new) = @_;
    return table_upsert($run, 'facts.tsv', @new);
}

sub claims_rows { # <run dir> -> every claims.tsv row
    my ($run) = @_;
    return read_tsv("$run/claims.tsv");
}

sub claims_append { # <run dir> [row of 5 fields (topic, text, source, date, status), ...] -> the allocated
    # ids: one row per entry, each with the next two-digit id (c01...) after the highest one present. The
    # id never repeats while rows stay, so claims are append-only by design; the caller reseals once.
    # Once verify has widened the table to the ten-column shape, new rows are born in that shape: the
    # width of the table is the widest row already present, short new rows get '-' in the verify columns.
    my ($run, @new) = @_;
    my @rows = read_tsv("$run/claims.tsv");
    my $width = 6;
    for my $r (@rows) { $width = scalar @$r if scalar @$r > $width }
    my $max = 0;
    for my $r (@rows) {
        $max = $1 if defined $r->[0] && $r->[0] =~ /\Ac([0-9]{2})\z/ && $1 > $max;
    }
    my @ids;
    for my $r (@new) {
        my $n = $max + 1;
        die "ledger: claims.tsv cannot hold more than 99 claims (the id is two digits)\n" if $n > 99;
        $max = $n;
        my $id = sprintf('c%02d', $n);
        my @row = ($id, @$r);
        push @row, '-' while @row < $width;
        push @rows, \@row;
        push @ids, $id;
        # the claim's source goes into sources.tsv as a second-hand one: nothing here marks it as
        # first-hand, so the weaker tier is taken (docs/design/pipeline.md §1). A row the fundamentals
        # gate wrote for a topic nobody registered a claim for carries 闸门 where a source would be:
        # it is a statement that nothing was found, not somebody's document
        my $src = $r->[2] // '';
        if ($src ne '' && $src ne '闸门') {
            my $url = $src =~ /\Ahttp/ ? $src : '-';
            sources_append($run, ['二手', '-', $src, '-', substr(utc_now(), 0, 10), $url]);
        }
    }
    write_atomic("$run/claims.tsv", join('', map { join("\t", @$_) . "\n" } @rows));
    return @ids;
}

sub claims_pad { # <run dir> <width>: pads every row to <width> fields with '-' — the shape verify gives
    # the whole table when it first records a verdict (ok or 源不可用); rows already that wide stay as they are
    my ($run, $width) = @_;
    my @rows = read_tsv("$run/claims.tsv");
    for my $r (@rows) { push @$r, '-' while scalar @$r < $width }
    write_atomic("$run/claims.tsv", join('', map { join("\t", @$_) . "\n" } @rows));
    return scalar @rows;
}

sub claims_import_verify { # <run dir> %updates (claim id -> [核验状态, 核验引用, 引句核对, 独立性, 标注]):
    # rewrites the given rows (id, then the five original columns 2-5, then the five verdict columns) and
    # pads every row of the table to the ten-column shape; the caller reseals once
    my ($run, %updates) = @_;
    my @rows = read_tsv("$run/claims.tsv");
    for my $r (@rows) {
        if (my $u = $updates{ $r->[0] }) {
            @$r = (@$r[0 .. 4], @$u);
        }
        push @$r, '-' while scalar @$r < 10;
    }
    write_atomic("$run/claims.tsv", join('', map { join("\t", @$_) . "\n" } @rows));
    return scalar @rows;
}

sub judgments_rows { # <run dir> -> every judgments.tsv row
    my ($run) = @_;
    return read_tsv("$run/judgments.tsv");
}

sub judgments_append { # <run dir> [row of 12 fields (type word, then the payload of pipeline.md §1), ...] ->
    # the allocated ids: one per entry, each with the next two-digit id of its kind (t thesis, s signpost,
    # e catalyst, a assumption, b scenario, r ruling, v rating, x execution card) after the highest one
    # of that kind present. The caller reseals once.
    my ($run, @new) = @_;
    my %prefix_of = (thesis => 't', signpost => 's', catalyst => 'e',
                     assumption => 'a', scenario => 'b', ruling => 'r', rating => 'v', execution => 'x');
    my @rows = judgments_rows($run);
    my %max;
    for my $r (@rows) {
        if (($r->[0] // '') =~ /\A([tesabrvx])([0-9]{2})\z/) {
            my ($p, $n) = ($1, $2);
            $max{$p} = $n if !defined $max{$p} || $n > $max{$p};
        }
    }
    my @ids;
    for my $r (@new) {
        my $type = $r->[0];
        my $p = $prefix_of{$type};
        die "ledger: unknown judgment type $type (thesis, signpost, catalyst, assumption, scenario, ruling, rating, execution)\n" unless defined $p;
        my $n = ($max{$p} // 0) + 1;
        die "ledger: judgments.tsv cannot hold more than 99 of type $type (the id is two digits)\n" if $n > 99;
        $max{$p} = $n;
        my $id = sprintf('%s%02d', $p, $n);
        push @rows, [$id, @$r];
        push @ids, $id;
    }
    write_atomic("$run/judgments.tsv", join('', map { join("\t", @$_) . "\n" } @rows));
    return @ids;
}

sub judgments_set_state { # <run dir> <id> <状态 text>: rewrites that row's 状态 column (12) in place,
    # leaving every other cell as it is; the caller reseals once
    my ($run, $id, $state) = @_;
    my @rows = judgments_rows($run);
    my $hit = 0;
    for my $r (@rows) {
        if (($r->[0] // '') eq $id) { $r->[11] = $state; $hit = 1; last }
    }
    die "ledger: no judgment with id $id\n" unless $hit;
    write_atomic("$run/judgments.tsv", join('', map { join("\t", @$_) . "\n" } @rows));
    return 1;
}

sub narrative_rows { # <run dir> -> every narrative.tsv row (chapter, text, registered at)
    my ($run) = @_;
    return read_tsv("$run/narrative.tsv");
}

sub narrative_set { # <run dir> <chapter> <text> <registered at>: one row per chapter (1-7), the last
    # write wins — an existing chapter's row is replaced in place, a new one is appended. The caller
    # reseals once.
    my ($run, $chapter, $text, $at) = @_;
    die "ledger: narrative chapter must be 1 to 7: $chapter\n" unless $chapter =~ /\A[1-7]\z/;
    die "ledger: narrative text must not carry a tab or a line break\n" if $text =~ /\t/ || $text =~ /\n/;
    die "ledger: narrative text must not be empty\n" if $text eq '';
    return table_upsert($run, 'narrative.tsv', [$chapter, $text, $at]);
}

sub series_store { # <run dir> <name> [date, close, ...]: the daily table series/<name>.tsv
    my ($run, $name, @rows) = @_;
    die "ledger: bad series name $name\n" unless $name =~ /\A[A-Za-z0-9_]+\z/;
    mkdir "$run/series" unless -d "$run/series";
    my $content = join('', map { "$_->[0]\t$_->[1]\n" } @rows);
    write_atomic("$run/series/$name.tsv", $content);
    return scalar @rows;
}

sub peers_rows { # <run dir> -> every peers.tsv row (id, CoinGecko id, slug, basis)
    my ($run) = @_;
    return read_tsv("$run/peers.tsv");
}

sub peers_append { # <run dir> [row of 3 fields (CoinGecko id, slug, basis), ...] -> the allocated ids:
    # one per entry, each with the next two-digit id (p01...) after the highest one present; the rows
    # are append-only (a refused registration is the caller's job, never a rewrite here). The caller
    # reseals once.
    my ($run, @new) = @_;
    my @rows = peers_rows($run);
    my $max = 0;
    for my $r (@rows) {
        $max = $1 if defined $r->[0] && $r->[0] =~ /\Ap([0-9]{2})\z/ && $1 > $max;
    }
    my @ids;
    for my $r (@new) {
        my $n = $max + 1;
        die "ledger: peers.tsv cannot hold more than 99 peers (the id is two digits)\n" if $n > 99;
        $max = $n;
        my $id = sprintf('p%02d', $n);
        push @rows, [$id, @$r];
        push @ids, $id;
    }
    write_atomic("$run/peers.tsv", join('', map { join("\t", @$_) . "\n" } @rows));
    return @ids;
}

sub risks_rows { # <run dir> -> every risks.tsv row (category, state, text, source, severity, theses, registered at)
    my ($run) = @_;
    return read_tsv("$run/risks.tsv");
}

sub risks_write { # <run dir> [row of 7 fields, ...]: the whole table as the caller has worked it out —
    # the caller reads the rows, keeps what stays and appends or replaces; the table is written as
    # given, an empty list writes an empty file. The caller reseals once.
    my ($run, @rows) = @_;
    write_atomic("$run/risks.tsv", join('', map { join("\t", @$_) . "\n" } @rows));
    return scalar @rows;
}

sub sources_rows { # <run dir> -> every sources.tsv row (id, tier, publisher, document, published, retrieved, url)
    my ($run) = @_;
    return read_tsv("$run/sources.tsv");
}

sub sources_append { # <run dir> [row of 6 fields (tier, publisher, document, published, retrieved, url), ...]
    # -> the ids of the rows that were new. A row is the same source as one already in the table when
    # tier, publisher, document and url all match: it is not written twice. Ids run n01, n02... in the
    # order of registration. Rows that were in the ledger before this table existed are not backfilled.
    my ($run, @new) = @_;
    my @rows = sources_rows($run);
    my %seen;
    for my $r (@rows) {
        $seen{ join("\t", map { $r->[$_] // '' } 1, 2, 3, 6) } = 1;
    }
    my $max = 0;
    for my $r (@rows) {
        $max = $1 if defined $r->[0] && $r->[0] =~ /\An([0-9]{2})\z/ && $1 > $max;
    }
    my @ids;
    for my $r (@new) {
        my $key = join("\t", map { $r->[$_] // '' } 0, 1, 2, 5);
        next if $seen{$key}++;
        my $n = $max + 1;
        die "ledger: sources.tsv cannot hold more than 99 sources (the id is two digits)\n" if $n > 99;
        $max = $n;
        my $id = sprintf('n%02d', $n);
        push @rows, [$id, @$r];
        push @ids, $id;
    }
    write_atomic("$run/sources.tsv", join('', map { join("\t", @$_) . "\n" } @rows)) if @ids;
    return @ids;
}

my %NUM_UNIT_SCALE = ('亿美元' => 1e8, '万美元' => 1e4, '亿枚' => 1e8, '万枚' => 1e4,
                      '亿' => 1e8, '万' => 1e4, '美元' => 1, '枚' => 1, '%' => 1, '倍' => 1);
my %NUM_UNIT_KIND = ('亿美元' => 'money', '万美元' => 'money', '美元' => 'money', '亿枚' => 'count',
                     '万枚' => 'count', '枚' => 'count', '%' => 'pct', '倍' => 'mult', '亿' => 'scale', '万' => 'scale');
# which source kinds may back a written unit; 亿/万 alone does not say whether it is money or a count
my %NUM_BACKED_BY = (money => { money => 1, scale => 1 }, count => { count => 1, scale => 1 },
                     scale => { money => 1, count => 1, scale => 1 }, pct => { pct => 1 }, mult => { mult => 1 });
my $NUM_UNIT_RE = qr/亿美元|万美元|亿枚|万枚|美元|枚|亿|万|%|倍/;

sub numbers_in_prose { # <source text> -> [value, kind] of every number that carries a unit (or a $ sign)
    my ($text) = @_;
    my @out;
    return @out unless defined $text;
    # "5-10%": the first end borrows the unit of the second
    while ($text =~ /([0-9]+(?:\.[0-9]+)?)\s*(?:-|~|～|至|到|–|—)\s*\$?[0-9]+(?:\.[0-9]+)?\s*($NUM_UNIT_RE)/g) {
        push @out, [ $1 * $NUM_UNIT_SCALE{$2}, $NUM_UNIT_KIND{$2} ];
    }
    while ($text =~ /(\$\s*)?([0-9]+(?:\.[0-9]+)?)\s*($NUM_UNIT_RE)?/g) {
        my ($dollar, $v, $u) = ($1, $2, $3);
        if (defined $u) {
            my $kind = defined $dollar && $NUM_UNIT_KIND{$u} eq 'scale' ? 'money' : $NUM_UNIT_KIND{$u};
            push @out, [ $v * $NUM_UNIT_SCALE{$u}, $kind ];
        }
        elsif (defined $dollar) { push @out, [ $v + 0, 'money' ] }
    }
    return @out;
}

my %FACT_UNIT_KIND = ('USD' => 'money', '枚' => 'count', '%' => 'pct', '倍' => 'mult');

sub fact_number { # <fact value> <fact unit> -> ([magnitude, kind]) or () when it cannot back a written number
    my ($v, $unit) = @_;
    return () unless defined $v && $v =~ /\A-?[0-9]+(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?\z/;
    my $kind = $FACT_UNIT_KIND{ $unit // '' } or return ();
    return ([ abs($v), $kind ]);
}

sub checkable_sentences { # <text> -> the sentences (delimiters kept) that no [推断] tag exempts
    my ($text) = @_;
    # ASCII '.' only ends a sentence before whitespace or end of text so 3.14 and venice.ai stay intact
    my @parts = split /(。|！|？|\n|\.(?=\s|\z))/, $text // '';
    my @out;
    while (@parts) {
        my $body = shift @parts;
        my $s = $body . (@parts ? shift @parts : '');
        # a tag standing alone after a full stop belongs to the sentence it follows
        if (@out && $body =~ /\A\s*\[推断\]\s*\z/) { $out[-1] .= $s; next }
        push @out, $s;
    }
    return grep { !/\[推断\]/ } @out;
}

sub orphan_text_numbers { # <text> <pool arrayref of [value, kind]> -> list of unmatched "num unit" strings
    # Only quantities carrying an explicit unit are checked (bare counters like 第 1 法 are not figures).
    my ($text, $pool) = @_;
    my @bad;
    for my $sentence (checkable_sentences($text)) {
        while ($sentence =~ /([0-9]+(?:\.[0-9]+)?)\s*($NUM_UNIT_RE)/g) {
            my ($w, $u) = ($1, $2);
            my $dec = ($w =~ /\.([0-9]+)\z/) ? length($1) : 0;
            my $backed = $NUM_BACKED_BY{ $NUM_UNIT_KIND{$u} };
            push @bad, "$w$u" unless grep {
                $backed->{ $_->[1] }
                    && abs((sprintf('%.*f', $dec, $_->[0] / $NUM_UNIT_SCALE{$u}) + 0) - $w) <= 1e-9
            } @$pool;
        }
    }
    return @bad;
}

1;
