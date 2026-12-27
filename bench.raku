# Runs a suite on every engine of engines.conf and records each run.
#
#   raku bench.raku SUITE [--rounds=N] [--only=TEXT] [--first=N] [--engines=a,b]
#
# Any Raku runs this file. The programs run strictly one at a time, and the
# engine that goes first changes from one program and round to the next.
# The runs are appended to a new file in results/MACHINE/, one line each, as
# they finish; `report.raku` makes a table of it.

use lib $*PROGRAM.absolute.IO.parent.add('lib').Str;
use Timed;

my %*SUB-MAIN-OPTS = :named-anywhere;

my $here = $*PROGRAM.absolute.IO.parent;

sub expand(Str $s --> Str) { $s.subst('$HOME', %*ENV<HOME>, :g) }

sub lines-of(IO::Path $f) { $f.lines.map(*.trim).grep({ $_ && !.starts-with('#') }) }

sub read-engines() {
    my $f = $here.add('engines.conf');
    die "no engines.conf: copy engines.example.conf and edit it" unless $f.e;
    lines-of($f).grep({ !.contains('=') }).map({
        my @w = expand($_).words;
        # `NAME compile COMMAND`: an engine that builds each program into a binary first
        @w[1] eq 'compile'
            ?? %( name => @w[0], compile => [@w[2..*]], bin => {} )
            !! %( name => @w[0], cmd => [@w[1..*]] )
    }).list
}

# The `machine = NAME` line of engines.conf: the folder this machine's results go in
sub machine-id(--> Str) {
    my $line = lines-of($here.add('engines.conf')).first(/^ machine \s* '='/);
    my $id = $line ?? $line.split('=', 2)[1].trim !! '';
    die "engines.conf needs a line `machine = NAME`, as in engines.example.conf"
        unless $id ~~ /^ <[a..z 0..9]> <[a..z 0..9 -]>* $/;
    $id
}

sub read-suite(Str $name) {
    my $f = $here.add("suites/$name.suite");
    my %s = name => $name, skip => {}, args => '';
    for lines-of($f) -> $l {
        my ($k, $v) = $l.split('=', 2).map(*.trim);
        if $k eq 'skip' { my ($file, $why) = $v.split(':', 2).map(*.trim); %s<skip>{$file} = $why }
        else { %s{$k} = $v }
    }
    %s<root> = %*ENV{%s<env>} // expand(%s<root>);
    %s
}

# `a/*/*.t` relative to a directory; `*` stays inside one path part.
sub glob(IO::Path $root, Str $pattern) {
    my @dirs = '';
    for $pattern.split('/') -> $part {
        my @bits = $part.split('*');
        my @next;
        for @dirs -> $d {
            my $at = $d ?? $root.add($d) !! $root;
            next unless $at.d;
            my @names = @bits == 1 ?? ($part,) !! $at.dir.map(*.basename).grep({
                .chars >= @bits[0].chars + @bits[*-1].chars
                    && .starts-with(@bits[0]) && .ends-with(@bits[*-1]) && !.starts-with('.')
            }).sort;
            @next.append: @names.map({ $d ?? "$d/$_" !! $_ }).grep({ $root.add($_).e });
        }
        @dirs = @next;
    }
    @dirs
}

sub first-line(*@cmd --> Str) {
    my $p = try run(|@cmd, :out, :err);
    return '' without $p;
    my $o = $p.out.slurp(:close); $p.err.slurp(:close);
    ($o.lines.grep(*.trim)[0] // '').trim
}

# What the machine is made of, for a reader who no longer has it
sub hardware(--> Str) {
    my $mac = $*KERNEL.name eq 'darwin';
    my $cpu = $mac ?? first-line('sysctl', '-n', 'machdep.cpu.brand_string')
                   !! first-line('sh', '-c', 'sed -n "s/^model name[^:]*: //p" /proc/cpuinfo');
    my $cores = $mac ?? first-line('sysctl', '-n', 'hw.ncpu') !! first-line('nproc');
    my $bytes = $mac ?? first-line('sysctl', '-n', 'hw.memsize')
                     !! first-line('sh', '-c', 'awk "/^MemTotal/ { printf \"%d\", \$2 * 1024 }" /proc/meminfo');
    ($cpu || 'unknown processor', "$cores cores", $bytes ~~ /^\d+$/ ?? "{($bytes / 2 ** 30).round} GB" !! 'unknown memory').join(', ')
}

# The commit of the checkout a file is in, if it is in one. An engine's version
# may be the same for years (`mutsu 1.0.0`), and then this says more. It is where
# the checkout is now, which can be later than what the binary was built from.
sub checkout(Str $path --> Str) {
    my $dir = $path.IO.parent.Str;
    my $c = first-line('git', '-C', $dir, 'rev-parse', '--short', 'HEAD');
    $c && first-line('git', '-C', $dir, 'status', '--porcelain', '-uno') ?? "{$c}-modified" !! $c
}

# The committed files of a checkout, in a directory of our own, with the comments
# that excuse an implementation from a test (`#?rakudo todo …`) blanked. Raku++
# obeys those by default and the others do not, so left alone they would be a
# head start. The lines stay, so line numbers do too.
sub unfudged(%s, IO::Path $root, IO::Path $to) {
    mkdir $to;
    my $r = run('sh', '-c', 'git -C "$1" archive HEAD | tar -x -C "$2"', 'sh', $root.Str, $to.Str);
    die "could not copy $root" unless $r.exitcode == 0;
    for %s<files>.words.map({ |glob($to, $_) }) -> $file {
        my $f = $to.add($file);
        my $text = $f.slurp(:enc<latin1>);             # bytes in, the same bytes out
        next unless $text.contains('#?');
        $f.spurt($text.subst(/^^ (\h* '#') '?' <?before \w>/, { "$0 " }, :g), :enc<latin1>);
    }
    $to
}

my $tmp = $*TMPDIR.add("raku-bench-$*PID");

sub run-one(%e, %s, Str $file --> Hash) {
    my @cmd = %e<compile> ?? %e<bin>{$file} !! (|%e<cmd>, $file);
    my %r = timed($tmp, %s<root>.IO, +%s<limit>, |@cmd, |%s<args>.words);
    %r<out> = $tmp.add('out').slurp(:enc<utf8-c8>);
    %r
}

# Builds a program for an engine with a compile step, untimed by the rounds: the
# build gets a line of its own, round 0, whose verdict is `native` or `bundled`
# (Raku++ embedded its interpreter for what it cannot compile yet) or
# `uncompiled`. A binary's very first start is dearer than the next, so it is
# started once before it is timed.
my $built = 0;
sub compile-one(%e, %s, Str $file --> List) {
    my $out = $tmp.add("bin-{%e<name>}-{$built++}").Str;
    my @cmd = %e<compile>.map({ .subst('{file}', $file).subst('{out}', $out) });
    my %r = timed($tmp, %s<root>.IO, +(%s<compile-limit> // 900), |@cmd);
    if %r<late> || %r<exit> != 0 || !$out.IO.e {
        %e<bin>{$file}:delete;
        return 'uncompiled', %r;
    }
    %e<bin>{$file} = $out;
    my $info = first-line(%e<compile>[0], '--exe-info', $out);
    my $mode = $info ~~ / '"mode":"' (\w+) '"' / ?? ~$0 !! 'compiled';
    timed($tmp, %s<root>.IO, +%s<limit>, $out, |%s<args>.words);
    ($mode eq 'bundle' ?? 'bundled' !! $mode), %r
}

# How long a program says it took is never an answer: a line of its own in
# mutsu's benchmarks, `wall=347ms` at the end of one in Raku++'s parmap. Two runs
# that took the same number of milliseconds made that look like a fixed answer.
sub answer(Str $out) {
    $out.lines.grep({ !.starts-with('bench-section-seconds:') }).join("\n").subst(/<|w> 'wall=' \d+ 'ms'/, 'wall=', :g)
}

my regex number { '-'? \d+ [ '.' \d+ ]? [ <[eE]> <[+-]>? \d+ ]? }

# same, close (only numbers differ, by less than a millionth) or differs
sub alike(Str $a, Str $b --> Str) {
    return 'same' if $a eq $b;
    return 'differs' if $a.split(/<number>/).join("\0") ne $b.split(/<number>/).join("\0");
    for $a.comb(/<number>/) Z $b.comb(/<number>/) -> ($x, $y) {
        next if $x eq $y;
        my ($p, $q) = $x.Num, $y.Num;
        return 'differs' if ($p - $q).abs > 1e-6 * max($p.abs, $q.abs, 1e-6);
    }
    'close'
}

# passed and planned of the outermost TAP; a TODO or SKIP line is not a failure
sub tap(Str $out) {
    my ($plan, $ok, $bad) = 0, 0, 0;
    for $out.lines {
        when /^ '1..' (\d+) /    { $plan = +$0 }
        when .starts-with('ok ') { $ok++ }
        when /^ 'not ok ' /      { /'#' \s* TODO/ ?? $ok++ !! $bad++ }
    }
    %( :$ok, plan => max($plan, $ok + $bad) )
}

# Raku++'s regression programs check themselves: PASS on the last line, or TAP
sub self-check(%r --> Str) {
    return 'failed' if %r<exit> != 0;
    my %t = tap(%r<out>);
    (%r<out>.lines.tail // '') eq 'PASS' || (%t<plan> && %t<ok> == %t<plan>) ?? 'pass' !! 'failed'
}

sub verdict(%s, %r, %ref, Bool $unstable --> Str) {
    return 'timeout' if %r<late>;
    return 'crashed' if 128 < %r<exit> < 160;       # a signal; 255 is an ordinary `die`
    return self-check(%r) if %s<check> eq 'self';
    if %s<check> eq 'tap' {
        my %t = tap(%r<out>);
        return 'failed' unless %t<plan>;
        return %t<ok> == %t<plan> && %r<exit> == 0 ?? 'pass' !! "partial %t<ok>/%t<plan>";
    }
    return 'failed'    if %r<exit> != 0 && %ref<exit> == 0;
    return 'unchecked' if %ref<late> || %ref<exit> != 0 || $unstable || !answer(%ref<out>).trim;
    %r<exit> == %ref<exit> ?? alike(answer(%ref<out>), answer(%r<out>)) !! 'failed'
}

sub MAIN(Str $suite, Int :$rounds = 1, Str :$only = '', Int :$first = 0, Str :$engines = '') {
    my @engines = read-engines();
    my %s = read-suite($suite);
    my $root = %s<root>.IO;
    die "no $suite at $root: set %s<env>" unless $root.d;
    my $ref = @engines[0];
    my @run = $engines ?? @engines.grep({ .<name> eq any($engines.split(',')) }) !! @engines;

    my @files = %s<files>.words.map({ |glob($root, $_) }).grep({ .contains($only) && !(%s<skip>{.IO.basename}:exists) });
    @files = @files.head($first) if $first;
    die "no programs match" unless @files;

    mkdir $tmp;
    LEAVE run('rm', '-rf', $tmp.Str);
    my $commit = first-line('git', '-C', ~$root, 'rev-parse', '--short', 'HEAD');
    my $dirty = first-line('git', '-C', ~$root, 'status', '--porcelain', '-uno') ?? '-modified' !! '';
    if %s<unfudge> { %s<root> = unfudged(%s, $root, $tmp.add('suite')).Str; $dirty = '' }
    my $machine = machine-id();
    my $dir = $here.add("results/$machine");
    mkdir $dir;
    my $stamp = DateTime.now.utc.Str.substr(0, 19).trans(':' => '-');
    my $path = $dir.add("$stamp-$suite.tsv");
    my $out = $path.open(:x);                       # a run never writes over another
    sub put-line(*@f) { $out.say(@f.join("\t")); $out.flush }
    put-line "# format=2";
    put-line "# suite=$suite";
    put-line "# title=%s<title>";
    put-line "# check=%s<check>";
    put-line "# commit=$commit$dirty";
    put-line "# overhead={overhead($tmp)}";
    put-line "# machine=$machine";
    put-line "# system={first-line('uname', '-srm')}";
    put-line "# hardware={hardware()}";
    put-line "# bench={checkout($here.add('bench.raku').Str)}";
    put-line "# rounds=$rounds";
    # A run of some of the programs or engines is a trial, and no part of the history
    my @partial = ("--only=$only" if $only), ("--first=$first" if $first), ("--engines=$engines" if $engines);
    put-line "# partial={@partial.join(' ')}" if @partial;
    # A version alone does not say which build it was, so the file's hash goes with it.
    for @run -> %e {
        my $bin = (%e<cmd> // %e<compile>)[0];
        my $sha = first-line('shasum', '-a', '256', $bin).substr(0, 12);
        my $how = %e<compile> ?? ', compiling with ' ~ %e<compile>.skip.grep({ .starts-with('-') && $_ ne '-o' }).join(' ') !! '';
        my $at = checkout($bin);
        put-line "# engine %e<name>={first-line($bin, '--version') || 'no --version'}{$at ?? ", checkout at $at" !! ''}{$how}{$sha ?? " [$sha]" !! ''}";
    }
    # A program that changes starts a new history, so each one's hash is kept
    if %s<check> eq 'output' {
        put-line "# program $_={first-line('shasum', '-a', '256', %s<root>.IO.add($_).Str).substr(0, 12)}" for @files;
    }
    put-line <program round engine verdict exit wall cpu kib instructions load>;

    # The first start of a binary is several times dearer than the next ones.
    run-one($_, %s, @files[0]) for @run.grep({ !.<compile> });

    my $turn = 0;
    for @files -> $file {
        # The answer to compare with, and whether it is the same twice.
        my %ref = %s<check> eq 'output' || %s<agreed> ?? run-one($ref, %s, $file) !! %();
        # A project's own test counts only where the reference passes it too.
        if %s<agreed> && verdict(%s, %ref, %ref, False) ne 'pass' {
            put-line $file, 1, $ref<name>, 'excluded', |%ref<exit wall cpu kib instr>, '';
            say "$file  excluded: $ref<name> does not pass it";
            next;
        }
        my $unstable = False;
        if %s<check> eq 'output' && !%ref<late> && %ref<exit> == 0 {
            $unstable = answer(run-one($ref, %s, $file)<out>) ne answer(%ref<out>);
        }
        my %seen;
        for @run.grep(*.<compile>) -> %e {
            my ($v, %r) = compile-one(%e, %s, $file);
            put-line $file, 0, %e<name>, $v, |%r<exit wall cpu kib instr>, '';
            %seen{%e<name>} = $v if $v eq 'uncompiled';
        }
        for 1..$rounds -> $round {
            for @run.rotate($turn++) -> %e {
                next if (%seen{%e<name>} // '') eq 'timeout' | 'uncompiled';   # once is enough
                my %r = run-one(%e, %s, $file);
                my $v = verdict(%s, %r, %ref, $unstable);
                %seen{%e<name>} = $v;
                my $load = first-line('uptime').comb(/\d+ <[.,]> \d+/).tail(3)[0] // '';
                put-line $file, $round, %e<name>, $v, |%r<exit wall cpu kib instr>, $load;
            }
        }
        for @run.grep(*.<compile>) { .IO.unlink with .<bin>{$file}:delete }
        say "$file  ", @run.map({ "$_<name>: " ~ (%seen{$_<name>} // '-') }).join(', ');
    }
    put-line "# finished={DateTime.now.utc.Str.substr(0, 19)}Z";
    $out.close;
    say "\n$path";
}
