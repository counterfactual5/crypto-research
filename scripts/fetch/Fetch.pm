package Fetch;
# The stage-facing fetch helper. Runs the fetch command the entry resolved (CR_FETCH_CMD: one command,
# split on whitespace, <url> <outfile> appended), saves each raw body and its status under <run>/raw/ and
# classifies the outcome per docs/design/pipeline.md §2:
#   no response, or 5xx / 401 / 403 / 408 / 429  -> "down"       (源不可用)
#   2xx                                          -> "ok"
#   400, 404 and the other 4xx, or a 2xx body without the wanted field -> "not_found" (检索范围内未发现)
use strict;
use warnings;
use Exporter qw(import);
use JSON::PP ();
our @EXPORT_OK = qw(fetch fetch_json retry_down);

sub _save { # <path> <content>
    my ($path, $content) = @_;
    open my $h, '>', $path or die "fetch: cannot write $path: $!\n";
    print {$h} $content;
    close $h;
    return 1;
}

sub fetch { # <run dir> <name> <url> -> {class, status, body, body_path, reason}
    my ($run, $name, $url) = @_;
    my $cmd = $ENV{CR_FETCH_CMD};
    die "fetch: CR_FETCH_CMD is not set (the entry resolves it)\n" unless defined $cmd && $cmd ne '';
    die "fetch: bad raw name $name\n" unless $name =~ /\A[A-Za-z0-9_]+\z/;
    my $raw = "$run/raw";
    mkdir $raw unless -d $raw;
    my $body_f = "$raw/$name.body";
    my @cmd = split /\s+/, $cmd;
    push @cmd, $url, $body_f;
    # list-form pipe open: no shell, so "?&=" inside a URL stays one argument; stderr of the fetch command
    # flows through for diagnostics
    my $fh;
    unless (open $fh, '-|', @cmd) {
        _save("$raw/$name.status", "none\n");
        return { class => 'down', status => undef, body => undef, body_path => $body_f,
                 reason => '源不可用（无响应）' };
    }
    my $first = <$fh>;
    my $second = <$fh>; # optional: the Retry-After seconds of the response
    close $fh;
    my ($retry_after) = defined $second ? $second =~ /\A\s*([0-9]+)\s*\z/ : ();
    my $rc = $? >> 8;
    my ($code) = defined $first ? ($first =~ /\A\s*([0-9]+)/ ? ($1) : ()) : ();
    if ($rc != 0 || !defined $code) {
        _save("$raw/$name.status", "none\n");
        return { class => 'down', status => undef, body => undef, body_path => $body_f,
                 reason => '源不可用（无响应）' };
    }
    _save("$raw/$name.status", "$code\n");
    my $body = '';
    if (open my $b, '<', $body_f) { local $/; $body = <$b> // ''; close $b }
    my $class = _classify($code);
    my $reason = $class eq 'ok' ? '' : ($class eq 'down' ? "源不可用（HTTP $code）" : "检索范围内未发现（HTTP $code）");
    return { class => $class, status => $code, body => $body, body_path => $body_f, reason => $reason,
             retry_after => $retry_after };
}

sub retry_down { # <coderef: () -> fetch/fetch_json result> -> result after up to 3 tries on transient "down"
    # Only class "down" (no response, 5xx, 429, connection drop) is retried; "not_found" (4xx such as 400/404,
    # non-JSON or missing field) is deterministic and returned at once. Callers pass the same raw name so a
    # later successful attempt overwrites the failed attempt's saved body and status.
    my ($fn) = @_;
    my $r;
    for my $try (1 .. 3) {
        $r = $fn->();
        last if (($r->{class} // '') ne 'down' || $try == 3);
        select(undef, undef, undef, retry_wait($r, $try));
    }
    return $r;
}

sub retry_wait { # <result> <try just made> -> seconds to pause before the next one
    my ($r, $try) = @_;
    return 0.2 unless ($r->{status} // 0) == 429; # a rate limit is counted per minute: 0.2s cannot clear it
    my $after = $r->{retry_after};
    return $after < 30 ? $after : 30 if defined $after;
    return $try == 1 ? 3 : 10;
}

sub _classify { # <http code> -> ok | down | not_found
    my ($code) = @_;
    return 'down' if $code =~ /\A5/ || $code =~ /\A(401|403|408|429)\z/;
    return 'ok' if $code =~ /\A2/;
    return 'not_found';
}

sub fetch_json { # fetch + decode the body as JSON; a body that is not JSON is "not_found"
    my ($run, $name, $url) = @_;
    my $r = fetch($run, $name, $url);
    return $r if $r->{class} ne 'ok';
    my $doc = eval { JSON::PP->new->decode($r->{body}) };
    if (!defined $doc || $@) {
        $r->{class} = 'not_found';
        $r->{reason} = '检索范围内未发现（响应不是 JSON）';
    }
    else { $r->{doc} = $doc }
    return $r;
}

1;
