# Prints a results file as Markdown: raku report.raku [results/MACHINE/FILE.tsv]
# Without a name, the newest one of any machine.

sub median(@v) { my @s = @v.sort(+*); @s %% 2 ?? (@s[@s/2 - 1] + @s[@s/2]) / 2 !! @s[(@s - 1) / 2] }

sub seconds($s) { $s.fmt($s < 0.1 ?? '%.3f' !! '%.2f') }

sub MAIN(Str $file?) {
    my $f = $file ?? $file.IO !! $*PROGRAM.absolute.IO.parent.add('results').dir.grep(*.d)
        .map({ |.dir.grep(*.ends-with('.tsv')) }).sort(*.basename).tail;
    my @lines = $f.lines;
    my %h = @lines.grep(*.starts-with('# ')).map({ my ($k, $v) = .substr(2).split('=', 2); $k => $v });
    my @names = @lines.grep(*.starts-with('# engine ')).map({ .substr(9).split('=', 2)[0] });
    my @rows = @lines.grep({ !.starts-with('#') }).skip(1).map({ [ .split("\t") ] });
    my @programs = @rows.map(*[0]).unique;
    my %by;
    %by{.[0]}{.[2]}.push($_) for @rows;

    say "## %h<title>\n";
    say "Commit %h<commit>, machine %h<machine> (%h<system>), load {@rows.map(*[9]).grep(*.chars).map({ .subst(',', '.').Rat }).minmax.gist}.\n";
    say "- **$_**: %h{"engine $_"}" for @names;
    say '';
    say "> $_" for @lines.grep(*.starts-with('# note=')).map(*.substr(7));
    say '' if %h<note>;

    my %tally;
    for @programs -> $p { for @names -> $e {
        with %by{$p}{$e} { my $v = .[*-1][3].words[0]; %tally{$e}{$v}++ }
    } }
    my @verdicts = <pass same close unchecked excluded partial differs failed crashed timeout>.grep({ my $v = $_; @names.first({ %tally{$_}{$v} }) });
    say "| | {@verdicts.join(' | ')} |";
    say "|---|{'---|' x @verdicts}";
    for @names -> $e { say "| $e | {@verdicts.map(-> $v { %tally{$e}{$v} // 0 }).join(' | ')} |" }

    return if %h<check> ne 'output';
    say "\nMedian seconds of the runs; a program that gave no right answer has no time. {%h<overhead> ?? "Starting and timing a program adds %h<overhead> s to each. " !! ''}`?`: the answer could not be checked.\n";
    say "| program | {@names.join(' | ')} |";
    say "|---|{'---:|' x @names}";
    for @programs -> $p {
        my @cells = @names.map(-> $e {
            my @r = (%by{$p}{$e} // ()).list;
            my $v = @r ?? @r[*-1][3] !! '-';
            $v eq any(<same close unchecked>)
                ?? seconds(median(@r.map({ +.[5] }))) ~ ($v eq 'unchecked' ?? ' ?' !! '')
                !! $v
        });
        say "| {$p.IO.basename.subst(/'.raku'$/, '')} | {@cells.join(' | ')} |";
    }
}
