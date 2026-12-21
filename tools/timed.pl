#!/usr/bin/env perl
# timed.pl LIMIT DIR COMMAND...
#
# Runs COMMAND with nothing on its standard input. Its output goes to DIR/out
# and DIR/err, and DIR/stats gets one line: exit code, 1 if it was killed for
# running past LIMIT seconds, wall seconds, CPU seconds, peak memory in KiB and
# instructions retired (0 where the system does not report them).
use strict; use warnings;
use Time::HiRes qw(time);
my ($limit, $dir, @cmd) = @ARGV;
unlink "$dir/usage";
my $flag = $^O eq 'darwin' ? '-l' : '-v';
my $t0 = time;
my $pid = fork // die "fork: $!";
if (!$pid) {
    setpgrp;                       # so a killed program takes its children along
    open STDIN,  '<', '/dev/null'  or die;
    open STDOUT, '>', "$dir/out"   or die;
    open STDERR, '>', "$dir/err"   or die;
    exec '/usr/bin/time', $flag, '-o', "$dir/usage", @cmd or exit 127;
}
my $late = 0;
$SIG{ALRM} = sub { $late = 1; kill 'KILL', -$pid };
alarm $limit;
waitpid $pid, 0;
my $wall = time - $t0;
my $rc = $? & 127 ? 128 + ($? & 127) : $? >> 8;
alarm 0;
kill 'KILL', -$pid;                # anything it left behind would disturb the next run
my ($cpu, $kib, $instr) = (0, 0, 0);
if (open my $u, '<', "$dir/usage") {
    while (<$u>) {
        $cpu = $1 + $2               if /real\s+([\d.]+) user\s+([\d.]+) sys/;
        $cpu += $1                   if /(?:User|System) time \(seconds\): ([\d.]+)/;
        $kib = int($1 / 1024)        if /(\d+)\s+maximum resident/;
        $kib = $1                    if /Maximum resident.*: (\d+)/;
        $instr = $1                  if /(\d+)\s+instructions retired/;
        $rc = 128 + $1               if /terminated by signal (\d+)/;
    }
}
open my $s, '>', "$dir/stats" or die;
printf $s "%d %d %.4f %.2f %d %d\n", $rc, $late, $wall, $cpu, $kib, $instr;
