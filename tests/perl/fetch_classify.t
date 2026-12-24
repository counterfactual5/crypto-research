#!/usr/bin/perl
# tests/perl/fetch_classify.t — the fetch helper's contract with stub fetch commands: the status line, the
# three failure classes of docs/design/pipeline.md §2 (no response or 5xx/401/403/408/429 -> down;
# 2xx -> ok; 400/404 and the other 4xx -> not_found) and the raw body plus status saved under <run>/raw/.
# Offline: stubs are shell scripts in a temp dir, the run lives in a temp home.
use strict;
use warnings;
use File::Temp qw(tempdir);
use lib "$ENV{CR_ROOT}/scripts/fetch";
use Fetch;

my ($n, $fail) = (0, 0);
sub ok_ { my ($name, $cond) = @_; $n++; if ($cond) { print "ok $n - $name\n" } else { $fail++; print "not ok $n - $name\n" } }
sub slurp { my ($p) = @_; open my $h, '<', $p or return undef; local $/; my $t = <$h>; close $h; return $t }

my $home = tempdir(CLEANUP => 1);
my $run = "$home/r001-20260101";
mkdir $run or die;
my $stub_dir = tempdir(CLEANUP => 1);

sub write_stub { # <name> <stdout with escapes> <exit code> <body>
    my ($name, $stdout, $rc, $body) = @_;
    open my $h, '>', "$stub_dir/$name" or die;
    print {$h} "#!/bin/sh\nprintf '%b' '$stdout'\nprintf '%s' '$body' > \"\$2\"\nexit $rc\n";
    close $h;
    chmod 0755, "$stub_dir/$name";
    return "bash $stub_dir/$name";
}

sub with_cmd {
    my ($cmd, $code) = @_;
    local $ENV{CR_FETCH_CMD} = $cmd;
    return $code->();
}

# 200 with a body: ok, body and status saved
my $cmd = write_stub('ok200', "200\n", 0, '{"a":1}');
my $r = with_cmd($cmd, sub { Fetch::fetch($run, 't_ok', 'https://example.invalid/x') });
ok_('a 200 response is class ok', $r->{class} eq 'ok' && $r->{status} == 200);
ok_('the response body is saved under raw/', slurp("$run/raw/t_ok.body") eq '{"a":1}');
ok_('the status is saved under raw/', slurp("$run/raw/t_ok.status") eq "200\n");
ok_('fetch_json decodes a 200 body', with_cmd($cmd, sub { Fetch::fetch_json($run, 't_ok2', 'https://example.invalid/x') })->{doc}{a} == 1);

# no response: down
$r = with_cmd(write_stub('dead', '', 7, ''), sub { Fetch::fetch($run, 't_dead', 'https://example.invalid/x') });
ok_('a fetch command that exits non-zero is down (源不可用)', $r->{class} eq 'down' && !defined $r->{status});
ok_('the failed attempt saves status none', slurp("$run/raw/t_dead.status") eq "none\n");

# a garbage status line is not a response either
$r = with_cmd(write_stub('garbage', "hello\n", 0, 'x'), sub { Fetch::fetch($run, 't_garbage', 'https://example.invalid/x') });
ok_('a non-numeric status line is down', $r->{class} eq 'down');

# 5xx and the down list
for my $code (500, 502, 503, 401, 403, 408, 429) {
    $r = with_cmd(write_stub("s$code", "$code\n", 0, 'oops'), sub { Fetch::fetch($run, "t_$code", 'https://example.invalid/x') });
    ok_("HTTP $code is 源不可用", $r->{class} eq 'down' && $r->{reason} =~ /源不可用/ && $r->{reason} =~ /\b$code\b/);
}

# 4xx without those codes: the source answered but nothing was found
for my $code (400, 404, 422) {
    $r = with_cmd(write_stub("c$code", "$code\n", 0, 'nope'), sub { Fetch::fetch($run, "c_$code", 'https://example.invalid/x') });
    ok_("HTTP $code is 检索范围内未发现", $r->{class} eq 'not_found' && $r->{reason} =~ /检索范围内未发现/);
}

# a 2xx body that is not JSON
$r = with_cmd(write_stub('badjson', "200\n", 0, 'not json {'), sub { Fetch::fetch_json($run, 't_badjson', 'https://example.invalid/x') });
ok_('a 2xx body that is not JSON is 检索范围内未发现', $r->{class} eq 'not_found' && $r->{reason} =~ /检索范围内未发现/);

# a URL with ? and & stays one argument through the list-form run
my $url_file = "$stub_dir/url_seen";
open my $h, '>', "$stub_dir/echoargs" or die;
print {$h} "#!/bin/sh\nprintf '%s\\n' \"\$1\" > $url_file\nprintf '200\\n'\nexit 0\n";
close $h;
chmod 0755, "$stub_dir/echoargs";
with_cmd("bash $stub_dir/echoargs", sub { Fetch::fetch($run, 't_args', 'https://example.invalid/api?x=1&y=2') });
ok_('the URL with ?& reaches the fetch command whole', slurp($url_file) eq "https://example.invalid/api?x=1&y=2\n");

# a missing CR_FETCH_CMD is an error, not a silent default
my $died = 0;
{
    local $ENV{CR_FETCH_CMD} = '';
    eval { Fetch::fetch($run, 't_nocmd', 'https://example.invalid/x') };
    $died = 1 if $@;
}
ok_('an unset CR_FETCH_CMD dies', $died);

# retry pacing: a rate limit waits Retry-After (capped at 30s) or 3s then 10s; other outages stay short
$r = with_cmd(write_stub('limited', "429\n7\n", 0, '{}'), sub { Fetch::fetch($run, 't_429', 'https://example.invalid/x') });
ok_('the second stdout line of a 429 is Retry-After', defined $r->{retry_after} && $r->{retry_after} == 7);
ok_('Retry-After sets the wait', Fetch::retry_wait($r, 1) == 7);
ok_('a long Retry-After is capped', Fetch::retry_wait({ status => 429, retry_after => 600 }, 1) == 30);
ok_('a bare 429 backs off 3s then 10s',
    Fetch::retry_wait({ status => 429 }, 1) == 3 && Fetch::retry_wait({ status => 429 }, 2) == 10);
ok_('a 503 keeps the short pause', Fetch::retry_wait({ status => 503 }, 2) == 0.2);

exit($fail ? 1 : 0);
