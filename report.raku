# Prints a results file as Markdown: raku report.raku [results/MACHINE/FILE.tsv]
# Without a name, the newest one of any machine.
#
#   raku report.raku FILE.tsv --since=OLD.tsv      what changed between two runs
#   raku report.raku FILE.tsv --since=previous     the same suite's run before it

use lib $*PROGRAM.absolute.IO.parent.add('lib').Str;
use Results;

my %*SUB-MAIN-OPTS = :named-anywhere;

sub since(%old, %new) {
    say "## %new<title>: what changed\n";
    say "| | before | after |\n|---|---|---|";
    say "| run | {%old<file>.basename} | {%new<file>.basename} |";
    for <machine system hardware commit bench> -> $k {
        my ($a, $b) = (%old{$k}, %new{$k}).map({ $_ // 'not recorded' });
        say "| $k | $a | {$a eq $b ne 'not recorded' ?? 'the same' !! $b} |";
    }
    for %new<engines>.list -> $e {
        my ($a, $b) = (%old<about>{$e}, %new<about>{$e}).map({ $_ // 'not run' });
        say "| $e | $a | {$a eq $b ?? 'the same' !! $b} |";
    }
    my @both = shared(%old, %new);
    my @gone = %old<programs>.grep({ $_ eq none(%new<programs>.list) });
    my @added = %new<programs>.grep({ $_ eq none(%old<programs>.list) });
    my @edited = %new<programs>.grep({ $_ eq any(%old<programs>.list) && $_ eq none(@both) });
    say "\n{+@both} programs are in both runs.";
    say "Gone: {@gone.join(', ')}." if @gone;
    say "New: {@added.join(', ')}." if @added;
    say "Changed, so left out: {@edited.join(', ')}." if @edited;
    if %new<check> ne 'output' {
        my ($a, $b) = tally(%old), tally(%new);
        say "\n| engine | passed before | after |\n|---|---:|---:|";
        say "| $_ | {$a{$_}<pass> // 0} | {$b{$_}<pass> // 0} |" for %new<engines>.grep({ %old<about>{$_}:exists });
    }
    my @changes = changes(%old, %new);
    if %new<check> eq 'output' {
        say "\nThe geometric mean of after over before, for the programs answered in both. An engine whose build is the same shows how far the figures move by themselves.\n";
        say "| engine | build | instructions | seconds | programs |\n|---|---|---:|---:|---:|";
        say "| {.<engine>} | {.<same-build> ?? 'the same' !! 'another'} | {change(.<instr>)} | {change(.<wall>)} | {.<n>} |" for @changes;
    }
    for @changes -> %c {
        next unless %c<moved> || %c<verdicts>;
        say "\n### %c<engine>\n";
        say "- {.[0]}: {change(.[1])}" for %c<moved>.list;
        say "- {.[0]}: was {.[1]}, now {.[2]}" for %c<verdicts>.list;
    }
}

sub MAIN(Str $file?, Str :$since) {
    my $f = $file ?? $file.IO !! $*PROGRAM.absolute.IO.parent.add('results').dir.grep(*.d)
        .map({ |.dir.grep(*.ends-with('.tsv')) }).sort(*.basename).tail;
    my %r = read-run($f);
    if $since {
        my $old = $since ne 'previous' ?? $since.IO
            !! $f.absolute.IO.parent.dir.grep({ .ends-with("-%r<suite>.tsv") && .basename lt $f.basename })
                 .sort(*.basename).grep({ read-run($_)<full> }).tail;
        die "no earlier run of %r<suite> beside $f" without $old;
        return since(read-run($old), %r);
    }
    my @names = %r<engines>.list;

    say "## %r<title>\n";
    say "Commit %r<commit>, machine %r<machine> (%r<system>), load {%r<load-min>}..{%r<load-max>}.\n";
    say "- **$_**: %r<about>{$_}" for @names;
    say '';
    say "> $_" for %r<notes>.list;
    say '' if %r<notes>;

    my %tally = tally(%r);
    my @verdicts = @VERDICTS.grep({ my $v = $_; @names.first({ %tally{$_}{$v} }) });
    say "| | {@verdicts.join(' | ')} |";
    say "|---|{'---|' x @verdicts}";
    for @names -> $e { say "| $e | {@verdicts.map(-> $v { %tally{$e}{$v} // 0 }).join(' | ')} |" }

    return if %r<check> ne 'output';
    say "\nMedian seconds of the runs; a program that gave no right answer has no time. {%r<overhead> ?? "Starting and timing a program adds %r<overhead> s to each. " !! ''}`?`: the answer could not be checked.{%r<engines>.first({ %r<about>{$_}.contains('compiling with') }) ?? ' `b`: the compiler bundled its interpreter, as it cannot compile the program yet.' !! ''}\n";
    say "| program | {@names.join(' | ')} |";
    say "|---|{'---:|' x @names}";
    for %r<programs>.list -> $p {
        my @cells = @names.map(-> $e {
            my $c = %r<cell>{$p}{$e};
            !$c ?? '-' !! answered($c<verdict>) ?? seconds($c<wall>) ~ ($c<verdict> eq 'unchecked' ?? ' ?' !! '') ~ (($c<build> // '') eq 'bundled' ?? ' b' !! '') !! $c<verdict>
        });
        say "| {$p.IO.basename.subst(/'.raku'$/, '')} | {@cells.join(' | ')} |";
    }
}
