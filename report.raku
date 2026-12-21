# Prints a results file as Markdown: raku report.raku [results/MACHINE/FILE.tsv]
# Without a name, the newest one of any machine.

use lib $*PROGRAM.absolute.IO.parent.add('lib').Str;
use Results;

sub MAIN(Str $file?) {
    my $f = $file ?? $file.IO !! $*PROGRAM.absolute.IO.parent.add('results').dir.grep(*.d)
        .map({ |.dir.grep(*.ends-with('.tsv')) }).sort(*.basename).tail;
    my %r = read-run($f);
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
