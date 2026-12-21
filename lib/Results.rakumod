unit module Results;

# Reads the files bench.raku writes. report.raku and tools/site.raku both use it,
# so the two can never read a file differently.

our @VERDICTS is export = <pass same close unchecked excluded partial differs failed crashed timeout uncompiled>;

#| A verdict that comes with a usable time: the answer was right, or could not be checked
sub answered(Str $v --> Bool) is export { so $v eq 'same' | 'close' | 'unchecked' }

sub median(@v) is export {
    my @s = @v.sort(+*);
    @s %% 2 ?? (@s[@s/2 - 1] + @s[@s/2]) / 2 !! @s[(@s - 1) / 2]
}

#| One results file: its header, its engines, and per program and engine the
#| last verdict and the medians of wall seconds, instructions and peak KiB.
sub read-run(IO::Path $f --> Hash) is export {
    my @lines = $f.lines;
    my %h;
    my @notes;
    my @engines;
    my %about;
    for @lines.grep(*.starts-with('# ')) -> $l {
        my ($k, $v) = $l.substr(2).split('=', 2);
        if $k eq 'note' { @notes.push: $v }
        elsif $k.starts-with('engine ') { @engines.push: $k.substr(7); %about{$k.substr(7)} = $v }
        else { %h{$k} = $v }
    }
    my @rows = @lines.grep({ !.starts-with('#') }).skip(1).map({ [ .split("\t") ] });
    my @programs = @rows.map(*[0]).unique;
    # Round 0 is the build of an engine that compiles each program first.
    my %runs;
    my %build;
    for @rows { if .[1] eq '0' { %build{.[0]}{.[2]} = $_ } else { %runs{.[0]}{.[2]}.push($_) } }
    my %cell;
    for @programs -> $p {
        for @engines -> $e {
            my @r = (%runs{$p}{$e} // ()).list;
            my $b = %build{$p}{$e};
            unless @r {
                %cell{$p}{$e} = %( verdict => $b[3], build => $b[3], build-wall => $b[5].Num ) if $b;
                next;
            }
            %cell{$p}{$e} = %(
                |($b ?? (build => $b[3], build-wall => $b[5].Num) !! ()),
                verdict => @r[*-1][3],
                wall    => median(@r.map(*[5].Num)),
                instr   => median(@r.map(*[8].Num)),
                kib     => median(@r.map(*[7].Num)),
            );
        }
    }
    my @load = @rows.map(*[9]).grep(*.chars).map(*.subst(',', '.').Num);
    my $stamp = $f.basename.substr(0, 19);
    %( |%h, :@notes, :@engines, :%about, :@programs, :%cell, file => $f,
       date => $stamp.substr(0, 10), stamp => $stamp,
       load-min => (@load ?? @load.min !! Num), load-max => (@load ?? @load.max !! Num) )
}

#| How many programs got each verdict, per engine
sub tally(%run --> Hash) is export {
    my %t;
    for %run<programs>.list -> $p {
        for %run<engines>.list -> $e {
            with %run<cell>{$p}{$e} { %t{$e}{.<verdict>.words[0]}++ }
        }
    }
    %t
}

#| How many times faster than the reference engine, as a geometric mean over the
#| programs both answered: `wall` or `instr`. Returns the ratio and how many
#| programs it rests on; the reference itself is 1.
sub speedup(%run, Str $engine, Str $by = 'wall' --> List) is export {
    my $ref = %run<engines>[0];
    my @r;
    for %run<programs>.list -> $p {
        my $a = %run<cell>{$p}{$ref} // next;
        my $b = %run<cell>{$p}{$engine} // next;
        next unless answered($a<verdict>) && answered($b<verdict>) && $a{$by} > 0 && $b{$by} > 0;
        @r.push: log($a{$by} / $b{$by});
    }
    @r ?? (exp(@r.sum / @r), +@r) !! (Num, 0)
}

#| For an engine that compiles each program first: how many builds came out
#| native, bundled or not at all, and the seconds they took
sub builds(%run, Str $engine --> Hash) is export {
    my %b;
    for %run<programs>.list -> $p {
        my $c = %run<cell>{$p}{$engine} // next;
        next unless $c<build>;
        %b{$c<build>}++;
        %b<seconds> += $c<build-wall>;
    }
    %b
}

sub seconds($s --> Str) is export { $s.fmt($s < 0.1 ?? '%.3f' !! '%.2f') }
