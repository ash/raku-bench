unit module Timed;

# Runs one program under a time limit and says what it cost.

# pid, parent and process group of everything that runs, but for the ps itself
sub processes() {
    my $p = run('ps', '-Ao', 'pid=,ppid=,pgid=,comm=', :out);
    $p.out.slurp(:close).lines.map(*.words).grep({ .[3] !~~ / [^ | '/'] ps $/ }).map({ [+.[0], +.[1], +.[2]] }).list
}

sub stop(@pids) { run('kill', '-KILL', |@pids.map(*.Str), :err).err.slurp(:close) if @pids }

# everything below this process
sub descendants() {
    my @all = processes();
    my @found = $*PID;
    my $from = 0;
    while $from < @found {
        my $parent = @found[$from++];
        @found.append: @all.grep({ .[1] == $parent }).map(*.[0]);
    }
    @found.skip(1).list
}

# What programs started and left running: it lost its parent, but it is still in
# our process group. What was already like that before the first run is not ours.
sub orphans() {
    my @all = processes();
    my $group = (@all.first({ .[0] == $*PID }) // [0, 0, -1])[2];
    @all.grep({ .[1] == 1 && .[2] == $group && .[0] != $*PID }).map(*.[0]).list
}
my $before = orphans().Set;
sub strays() { orphans().grep({ !$before{$_} }).list }

# macOS's own sh takes twice as long to start as dash does
my $sh = '/bin/dash'.IO.e ?? '/bin/dash' !! 'sh';

my $flag = $*KERNEL.name eq 'darwin' ?? '-l' !! '-v';

#| Runs @cmd in $cwd with nothing on its standard input, and its output in
#| $dir/out and $dir/err. Returns exit (128 and the signal for a killed one),
#| late (it ran past $limit seconds), wall and cpu seconds, kib of peak memory
#| and instr, the instructions retired: 0 where the system does not say.
sub timed(IO::Path $dir, IO::Path $cwd, Real $limit, *@cmd --> Hash) is export {
    my $usage = $dir.add('usage');
    $usage.unlink if $usage.e;
    my $done = Promise.new;
    my $late = False;
    my $watch = start {
        await Promise.anyof($done, Promise.in($limit));
        unless $done { $late = True; stop((|descendants(), |strays()).unique.list) }
    }
    my $t0 = now;
    # The shell points the output at the files and steps aside. A pipe to us would
    # stay open, and keep us waiting, for as long as any child of the program ran.
    my $p = run($sh, '-c', 'exec "$@" </dev/null >"$OUT" 2>"$ERR"', 'sh',
                '/usr/bin/time', $flag, '-o', $usage.Str, |@cmd, :cwd($cwd.Str),
                :env(%( |%*ENV, OUT => $dir.add('out').Str, ERR => $dir.add('err').Str )));
    my $wall = now - $t0;
    $done.keep;
    await $watch;
    stop(strays());

    my %r = exit => ($p.signal ?? 128 + $p.signal !! $p.exitcode), late => +$late,
            wall => $wall.fmt('%.4f'), cpu => 0, kib => 0, instr => 0;
    for ($usage.e ?? $usage.lines !! ()) {
        when / (<[\d.]>+) \s+ user \s+ (<[\d.]>+) \s+ sys /        { %r<cpu>  += $0 + $1 }
        when / [User|System] ' time (seconds): ' (<[\d.]>+) /      { %r<cpu>  += +$0 }
        when / (\d+) \s+ 'maximum resident' /                      { %r<kib>   = $0 div 1024 }
        when / 'Maximum resident' .* ': ' (\d+) /                  { %r<kib>   = +$0 }
        when / (\d+) \s+ 'instructions retired' /                  { %r<instr> = +$0 }
        when / 'terminated by signal ' (\d+) /                     { %r<exit>  = 128 + $0 }
    }
    %r
}

#| What the timing itself adds to every program, in seconds: a program that
#| does nothing, the median of 15 runs.
sub overhead(IO::Path $dir --> Str) is export {
    (^15).map({ +timed($dir, $dir, 10, 'true')<wall> }).sort[7].fmt('%.4f')
}
