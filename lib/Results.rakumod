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
#| Old files must stay readable: a file that cannot be read stops the site. The
#| first format had no `format`, `hardware`, `program` or `finished` lines.
sub read-run(IO::Path $f --> Hash) is export {
    my @lines = $f.lines;
    my %h;
    my @notes;
    my @engines;
    my %about;
    my %source;
    for @lines.grep(*.starts-with('# ')) -> $l {
        my ($k, $v) = $l.substr(2).split('=', 2);
        if $k eq 'note' { @notes.push: $v }
        elsif $k.starts-with('engine ') { @engines.push: $k.substr(7); %about{$k.substr(7)} = $v }
        elsif $k.starts-with('program ') { %source{$k.substr(8)} = $v }
        else { %h{$k} = $v }
    }
    die "$f is in format %h<format>, which this version cannot read" if (%h<format> // 1) > 2;
    # the first files have a remark in the title that is not shown any more
    %h<title> = .subst(/ \s* '(home turf of ' <-[)]>+ ')' $/, '') with %h<title>;
    die "$f has no $_" for <suite title check commit machine>.grep({ !%h{$_} });
    my @rows = @lines.grep({ !.starts-with('#') }).skip(1).map({ [ .split("\t") ] });
    with @rows.first({ .elems != 10 || .[3].words[0] eq none(|@VERDICTS, 'native', 'bundled', 'compiled') }) {
        die "$f: cannot read the line {.join(' ')}";
    }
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
    # the newer files say when they are whole; the first ones all are
    my $full = !%h<partial> && (!%h<format> || %h<finished>);
    %( |%h, :@notes, :@engines, :%about, :%source, :$full, :@programs, :%cell, file => $f,
       date => $stamp.substr(0, 10), stamp => $stamp,
       load-min => (@load ?? @load.min !! Num), load-max => (@load ?? @load.max !! Num),
       load-mid => (@load ?? median(@load) !! Num) )
}

#| Whether other work stretched the seconds of a run: a load, in the middle of
#| the run, of more than half the machine's cores
sub busy(%run --> Bool) is export {
    my $cores = (%run<hardware> // '') ~~ / (\d+) ' cores' / ?? +$0 !! 10;
    so %run<load-mid>.defined && %run<load-mid> > $cores / 2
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
sub speedup(%run, Str $engine, Str $by = 'wall', :@programs = %run<programs>.list --> List) is export {
    my $ref = %run<engines>[0];
    my @r;
    for @programs -> $p {
        my $a = %run<cell>{$p}{$ref} // next;
        my $b = %run<cell>{$p}{$engine} // next;
        next unless answered($a<verdict>) && answered($b<verdict>) && $a{$by} > 0 && $b{$by} > 0;
        @r.push: log($a{$by} / $b{$by});
    }
    @r ?? (exp(@r.sum / @r), +@r) !! (Num, 0)
}

sub timed(%run, Str $program, Str $engine --> Bool) {
    my $c = %run<cell>{$program}{$engine};
    so $c && answered($c<verdict>) && $c<wall> > 0
}

#| The engines whose mean seconds can stand beside the others': those that
#| answered at least half of the programs. One that answered fewer would leave
#| too few programs to compare the rest on.
sub counted(%run --> List) is export {
    %run<engines>.grep(-> $e { 2 * answers-of(%run, $e) >= %run<programs> }).list
}

#| The programs that mean seconds are taken over: the same source in every run
#| of the history, and answered by every counted engine in each. A mean over
#| other programs for each engine would favour the one that fails the slow ones.
sub common(@history --> List) is export {
    my %last = @history.tail;
    my @programs = %last<programs>.list;
    for @history -> %r {
        my @e = counted(%r).grep({ %last<about>{$_}:exists });
        my $in = shared(%r, %last).Set;
        @programs = @programs.grep(-> $p { $in{$p} && !@e.first(-> $e { !timed(%r, $p, $e) }) });
    }
    @programs.list
}

#| An engine's seconds for one program of a run, as a geometric mean over
#| `@programs`; none for an engine that is not counted
sub mean-seconds(%run, Str $engine, @programs) is export {
    return Num unless @programs && counted(%run).first($engine);
    return Num if @programs.first({ !timed(%run, $_, $engine) });
    exp(@programs.map({ %run<cell>{$_}{$engine}<wall>.log }).sum / @programs)
}

#| The programs two runs share. One whose source changed in between is another
#| program; where a run did not keep the sources' hashes, they count as the same.
sub shared(%old, %new --> List) is export {
    my $in = %old<programs>.Set;
    %new<programs>.grep(-> $p {
        $in{$p} && (!%old<source>{$p} || !%new<source>{$p} || %old<source>{$p} eq %new<source>{$p})
    }).list
}

#| The hash at the end of an engine's line: which build it was
sub build-id(%run, Str $engine --> Str) is export {
    (%run<about>{$engine} // '') ~~ / '[' (<[0..9 a..f]>+) ']' $ / ?? ~$0 !! ''
}

#| What became of each engine between two runs: over the programs both answered
#| in both, new over old for `instr` and `wall` as geometric means (below 1 is
#| faster), the programs that moved, and the verdicts that changed.
sub changes(%old, %new, :$threshold = 0.05 --> List) is export {
    my @both = shared(%old, %new);
    %new<engines>.grep({ %old<about>{$_}:exists }).map(-> $e {
        my (%logs, @moved, @verdicts);
        for @both -> $p {
            my $a = %old<cell>{$p}{$e} // next;
            my $b = %new<cell>{$p}{$e} // next;
            if answered($a<verdict>) && answered($b<verdict>) {
                for <instr wall> -> $by {
                    %logs{$by}.push(log($b{$by} / $a{$by})) if $a{$by} > 0 && $b{$by} > 0;
                }
                # Linux's `time` counts no instructions
                my $by = $a<instr> > 0 && $b<instr> > 0 ?? 'instr' !! 'wall';
                if $a{$by} > 0 && $b{$by} > 0 {
                    my $x = $b{$by} / $a{$by};
                    @moved.push: [ $p, $x ] if $x.log.abs > (1 + $threshold).log;
                }
            }
            elsif $a<verdict> ne $b<verdict> { @verdicts.push: [ $p, $a<verdict>, $b<verdict> ] }
        }
        my sub mean($by) { my @l = (%logs{$by} // ()).list; @l ?? exp(@l.sum / @l) !! Num }
        my $id = build-id(%new, $e);
        %( engine => $e, n => (%logs<wall> // ()).elems, instr => mean('instr'), wall => mean('wall'),
           same-build => ?($id && $id eq build-id(%old, $e)),
           moved => @moved.sort({ -.[1].log.abs, .[0] }).list, verdicts => @verdicts.list )
    }).list
}

#| How many times faster one run was than an older one, for one engine: the
#| geometric mean over the programs both answered. By instructions, or by
#| seconds where the system counts none.
sub faster(%old, %new, Str $engine) {
    my @r;
    for shared(%old, %new) -> $p {
        my $a = %old<cell>{$p}{$engine} // next;
        my $b = %new<cell>{$p}{$engine} // next;
        next unless answered($a<verdict>) && answered($b<verdict>);
        my $by = $a<instr> > 0 && $b<instr> > 0 ?? 'instr' !! 'wall';
        @r.push: log($a{$by} / $b{$by}) if $a{$by} > 0 && $b{$by} > 0;
    }
    @r ?? exp(@r.sum / @r) !! Num
}

#| An engine's speed in every run of a history (oldest first) against its own
#| first one, which is 1. Each run is compared with the one before it and the
#| steps are multiplied, so a program that is added, edited or first answered
#| later counts from then on and does not bend the line. A run without the
#| engine, or without an answer from it, has no value.
sub progress(@history, Str $engine --> List) is export {
    my (%last, @index);
    my $at = 1;
    for @history -> %r {
        unless answers-of(%r, $engine) { @index.push: Num; next }
        if %last {
            my $step = faster(%last, %r, $engine);
            $at *= $step if $step.defined;
        }
        %last := %r;
        @index.push: $at;
    }
    @index.list
}

#| The same for one program. Only the runs of the program as it is today count.
sub program-progress(@history, Str $program, Str $engine --> List) is export {
    my $today = @history.tail<source>{$program};
    my $first;
    @history.map(-> %r {
        my $c = %r<cell>{$program}{$engine};
        my $was = %r<source>{$program};
        if $c && answered($c<verdict>) && (!$today || !$was || $was eq $today) {
            my $by = $c<instr> > 0 ?? 'instr' !! 'wall';
            $first //= [ $by, $c{$by} ];
            $by eq $first[0] && $c{$by} > 0 ?? $first[1] / $c{$by} !! Num
        }
        else { Num }
    }).list
}

#| One program's seconds in every run where it was the program it is today
sub program-seconds(@history, Str $program, Str $engine --> List) is export {
    my $today = @history.tail<source>{$program};
    @history.map(-> %r {
        my $was = %r<source>{$program};
        timed(%r, $program, $engine) && (!$today || !$was || $was eq $today) ?? %r<cell>{$program}{$engine}<wall> !! Num
    }).list
}

#| One file of earlier/: our timings from before this site (tools/import-earlier.raku
#| writes them). Its points are in order, and `cell` has the seconds of a
#| program and an engine at each. A `held` engine was timed only once per
#| release of its own, so a value stands until the next one.
sub read-earlier(IO::Path $f --> Hash) is export {
    my (%h, %source, @points, %at, %cell);
    for $f.lines.grep(*.starts-with('# ')) -> $l {
        my ($k, $v) = $l.substr(2).split('=', 2);
        if $k.starts-with('program ') { %source{$k.substr(8)} = $v } else { %h{$k} = $v }
    }
    die "$f is in format %h<format>, which this version cannot read" if (%h<format> // 1) > 1;
    for $f.lines.grep({ !.starts-with('#') }).skip(1) -> $l {
        my ($date, $build, $program, $engine, $s) = $l.split("\t");
        my $i = %at{"$date $build"} //= do { @points.push: %( :$date, :$build ); @points.end };
        %cell{$program}{$engine}[$i] = $s.Num;
    }
    my @held = (%h<held> // '').words;
    for %cell.values -> %by {
        for %by.kv -> $e, @v {
            @v[$_] //= Num for ^@points;
            if $e eq any(@held) { @v[$_] //= @v[$_ - 1] for 1 ..^ @points }
        }
    }
    %( |%h, :%source, :@points, :%cell )
}

#| How many programs an engine answered, or passed where the programs are tests
sub answers-of(%run, Str $engine --> Int) is export {
    my $speed = %run<check> eq 'output';
    +%run<programs>.grep(-> $p {
        my $c = %run<cell>{$p}{$engine};
        $c && ($speed ?? answered($c<verdict>) !! $c<verdict> eq 'pass')
    })
}

#| A new/old ratio in words: +3.1%, -12%, 5.2× more, 3.0× less
sub change($x --> Str) is export {
    return '—' without $x;
    return $x.fmt('%.1f') ~ '× more' if $x >= 2;
    return (1 / $x).fmt('%.1f') ~ '× less' if $x <= 0.5;
    my $p = ($x - 1) * 100;
    $p.abs < 0.05 ?? '0%' !! $p.fmt('%+.1f') ~ '%'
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

#| The same to three digits, for what is compared from run to run
sub mean-of($s --> Str) is export {
    $s.fmt($s >= 100 ?? '%.0f' !! $s >= 10 ?? '%.1f' !! $s >= 1 ?? '%.2f' !! $s >= 0.1 ?? '%.3f' !! '%.4f')
}
