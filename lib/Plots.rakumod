unit module Plots;

# The site's charts of one run: a strip (each program a dot, one row per
# engine), a dot plot (each program a row) and a radial chart. All are plain
# SVG with log scales. site/charts.js adds hover and a switchable legend; the
# tables beside them carry the same numbers.

use Results;

sub esc(Str() $s) {
    $s.subst('&', '&amp;', :g).subst('<', '&lt;', :g).subst('>', '&gt;', :g).subst('"', '&quot;', :g)
}
sub f1($v --> Str) { $v.fmt('%.1f') }
sub short(Str $program --> Str) is export { $program.IO.basename.subst(/'.raku'$/, '') }
sub times($x --> Str) { $x.fmt($x >= 100 ?? '%.0f' !! $x >= 10 ?? '%.1f' !! '%.2f') ~ '×' }

# Each engine has a shape as well as a colour, so neither has to be told
# apart by colour alone
my %shape = rakudo => 'square', rakupp => 'disc', rakupp-exe => 'ring',
            mutsu => 'diamond', microraku => 'triangle';

sub mark(Str $engine, Str $colour, $x, $y, $r = 5 --> Str) {
    my $a = qq[fill="$colour" stroke="#fff" stroke-width="1.5"];
    given %shape{$engine} // 'disc' {
        when 'square'   { qq[<rect x="{f1($x - $r + 0.5)}" y="{f1($y - $r + 0.5)}" width="{f1(2 * $r - 1)}" height="{f1(2 * $r - 1)}" $a/>] }
        when 'ring'     { qq[<circle cx="{f1($x)}" cy="{f1($y)}" r="{f1($r - 1)}" fill="none" stroke="$colour" stroke-width="2.2"/>] }
        when 'diamond'  { my $d = $r + 1; qq[<path d="M{f1($x)} {f1($y - $d)}L{f1($x + $d)} {f1($y)}L{f1($x)} {f1($y + $d)}L{f1($x - $d)} {f1($y)}Z" $a/>] }
        when 'triangle' { my $d = $r + 1; qq[<path d="M{f1($x)} {f1($y - $d)}L{f1($x + $d)} {f1($y + $r)}L{f1($x - $d)} {f1($y + $r)}Z" $a/>] }
        default         { qq[<circle cx="{f1($x)}" cy="{f1($y)}" r="$r" $a/>] }
    }
}

sub legend(@engines, &colour --> Str) {
    '<div class="legend">' ~ @engines.map(-> $e {
        qq[<button type="button" class="key" data-name="{esc($e)}" aria-pressed="true"><svg class="shape" width="16" height="16" aria-hidden="true">{mark($e, colour($e), 8, 8)}</svg>{esc($e)}</button>]
    }).join(' ') ~ '</div>'
}

sub frame(Str $svg, Str $legend = '' --> Str) {
    qq[<div class="chart plot">{$legend}<div class="scroll">{$svg}</div></div>]
}

# Ticks for a log axis: the powers of ten inside it, with 3s between them when
# there are few
sub ticks($lo, $hi) {
    my @t = ($lo.log10.floor .. $hi.log10.ceiling).map(-> $p { |(10 ** $p, 3 * 10 ** $p) }).grep({ $lo <= $_ <= $hi });
    my @tens = @t.grep({ my $l = .log10; ($l - $l.round).abs < 1e-9 });
    @tens >= 4 ?? @tens !! @t
}
sub plain($v --> Str) { $v >= 1 ?? ~$v.Int !! $v.fmt('%.4f').subst(/0+$/, '') }

sub wall-of(%run, $p, $e) {
    my $c = %run<cell>{$p}{$e};
    $c && answered($c<verdict>) && $c<wall> > 0 ?? $c<wall> !! Num
}

sub answers(%run, @engines) { @engines.grep(-> $e { %run<programs>.first({ wall-of(%run, $_, $e).defined }) }).list }

#| Hover text for one program: every engine's seconds, or why it has none
sub values-of(%run, $p, @engines --> Str) {
    @engines.map(-> $e {
        my $c = %run<cell>{$p}{$e};
        my $v = wall-of(%run, $p, $e);
        esc($e) ~ '=' ~ ($v.defined ?? seconds($v) ~ ' s' !! esc($c ?? $c<verdict> !! 'not run'))
    }).join('|')
}

#| One row per engine, one dot per program: how many times faster than the
#| reference. The upright bar is the geometric mean.
sub strip(%run, &colour --> Str) is export {
    my $ref = %run<engines>[0];
    my @others = %run<engines>.skip(1).list;
    my %dots;
    for @others -> $e {
        %dots{$e} = %run<programs>.map(-> $p {
            my $a = wall-of(%run, $p, $ref);
            my $b = wall-of(%run, $p, $e);
            $a.defined && $b.defined ?? [ $p, $a / $b ] !! Empty
        }).sort({ .[1], .[0] }).list;
    }
    my @all = @others.map({ |%dots{$_}.map(*[1]) });
    return '' unless @all;

    my ($w, $left, $right, $top) = 760, 104, 84, 22;
    my $lo = min(@all.min / 1.25, 0.8);
    my $hi = max(@all.max * 1.25, 1.25);
    my sub px($v) { $left + ($w - $left - $right) * ($v / $lo).log / ($hi / $lo).log }

    my $y = $top;
    my @rows;
    for @others -> $e {
        # dots that would touch are stacked, away from the middle line
        my @placed;
        for %dots{$e}.list -> $d {
            my $x = px($d[1]);
            my $level = (0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6).first(-> $l {
                !@placed.first({ .[1] == $l && $x - .[0] < 10 })
            }) // 0;
            @placed.push: [ $x, $level, $d ];
        }
        my $deep = @placed ?? @placed.map({ .[1].abs }).max !! 0;
        my $h = max(40, 2 * $deep * 10 + 26);
        my $mid = $y + $h / 2;
        my $n = +@placed;
        my $s = qq[<text x="{$left - 12}" y="{f1($mid + 4)}" text-anchor="end" font-size="12" fill="#26261f">{esc($e)}</text>];
        if $n {
            my ($mean) = speedup(%run, $e, 'wall');
            my $mx = f1(px($mean));
            $s ~= qq[<line x1="$mx" x2="$mx" y1="{f1($y + 3)}" y2="{f1($y + $h - 3)}" stroke="{colour($e)}" stroke-width="7" stroke-opacity="0.22"/>];
            $s ~= @placed.map(-> $q {
                my $p = $q[2][0];
                qq[<g class="pt" data-x="{f1($q[0])}" data-y="{f1($mid + 10 * $q[1])}" data-title="{esc(short($p))}: {times($q[2][1])}" data-vals="{values-of(%run, $p, [$ref, $e])}">{mark($e, colour($e), $q[0], $mid + 10 * $q[1], 4.5)}</g>]
            }).join;
            $s ~= qq[<text x="{$w - $right + 12}" y="{f1($mid - 1)}" font-size="14" font-weight="600" fill="#26261f">{times($mean)}</text>];
            $s ~= qq[<text x="{$w - $right + 12}" y="{f1($mid + 13)}" font-size="10.5" fill="#6c6c64">{$n} of {+%run<programs>}</text>];
        }
        else {
            $s ~= qq[<text x="{$left + 8}" y="{f1($mid + 4)}" font-size="12" fill="#6c6c64" stroke="#fff" stroke-width="5" paint-order="stroke">no program answered</text>];
        }
        @rows.push: $s;
        $y += $h;
        @rows.push: qq[<line x1="0" x2="$w" y1="{f1($y)}" y2="{f1($y)}" stroke="#eeeee8"/>];
    }

    my $grid = ticks($lo, $hi).map(-> $t {
        my $x = f1(px($t));
        my $one = $t == 1;
        qq[<line x1="$x" x2="$x" y1="$top" y2="{f1($y)}" stroke="{$one ?? '#26261f' !! '#e3e3de'}" stroke-width="{$one ?? 1.5 !! 1}"/>]
        ~ qq[<text x="$x" y="{f1($y + 16)}" text-anchor="middle" font-size="11" fill="#6c6c64">{plain($t)}×</text>]
        ~ ($one ?? qq[<text x="$x" y="{$top - 8}" text-anchor="middle" font-size="11" fill="#26261f">{esc($ref)}</text>] !! '')
    }).join;
    frame(qq[<svg viewBox="0 0 $w {f1($y + 24)}" role="img" aria-label="How many times faster than {esc($ref)} each engine ran each program">{$grid}{@rows.join}</svg>])
}

#| One row per program, slowest on the reference first: every engine's seconds
sub dots(%run, &colour --> Str) is export {
    my $ref = %run<engines>[0];
    my @engines = answers(%run, %run<engines>);
    my @programs = %run<programs>.grep(-> $p { @engines.first({ wall-of(%run, $p, $_).defined }) })
                                 .sort({ -(wall-of(%run, $_, $ref) // 0), $_ }).list;
    my @all = @programs.map(-> $p { |@engines.map({ wall-of(%run, $p, $_) }).grep(*.defined) });
    return '' unless @all;

    my ($w, $left, $right, $top, $step) = 760, 214, 14, 22, 21;
    my ($lo, $hi) = @all.min / 1.3, @all.max * 1.3;
    my sub px($v) { $left + ($w - $left - $right) * ($v / $lo).log / ($hi / $lo).log }
    my $end = $top + $step * @programs;

    my $grid = ticks($lo, $hi).map(-> $t {
        my $x = f1(px($t));
        qq[<line x1="$x" x2="$x" y1="$top" y2="$end" stroke="#e3e3de"/>]
        ~ ($top - 8, $end + 16).map({ qq[<text x="$x" y="{$_}" text-anchor="middle" font-size="11" fill="#6c6c64">{plain($t)} s</text>] }).join
    }).join;
    my %series = @engines.map({ $_ => [] });
    my @rows;
    my @hits;
    for @programs.kv -> $i, $p {
        my $y = $top + $step * $i + $step / 2;
        my @v = @engines.map({ wall-of(%run, $p, $_) }).grep(*.defined);
        @rows.push: qq[<text x="{$left - 10}" y="{f1($y + 4)}" text-anchor="end" font-size="11.5" fill="#45453d">{esc(short($p))}</text>]
                  ~ qq[<line x1="{f1(px(@v.min))}" x2="{f1(px(@v.max))}" y1="{f1($y)}" y2="{f1($y)}" stroke="#d8d8d0" stroke-width="2"/>];
        @hits.push: qq[<rect class="spot" x="0" y="{f1($y - $step / 2)}" width="$w" height="$step" data-title="{esc(short($p))}" data-vals="{values-of(%run, $p, %run<engines>)}"/>];
        for @engines -> $e {
            my $v = wall-of(%run, $p, $e);
            %series{$e}.push(mark($e, colour($e), px($v), $y, 4.5)) if $v.defined;
        }
    }
    my $marks = @engines.map(-> $e { qq[<g class="s" data-name="{esc($e)}">{%series{$e}.join}</g>] }).join;
    frame(qq[<svg viewBox="0 0 $w {$end + 24}" role="img" aria-label="Seconds each engine took for each program, on a log scale">{$grid}{@rows.join}{$marks}{@hits.join}</svg>],
          legend(@engines, &colour))
}

#| One spoke per program, the radius the seconds on a log scale: an outline
#| nearer the centre is faster
sub radial(%run, &colour --> Str) is export {
    my @engines = answers(%run, %run<engines>);
    my @programs = %run<programs>.list;
    my @all = @programs.map(-> $p { |@engines.map({ wall-of(%run, $p, $_) }).grep(*.defined) });
    return '' unless @all && @programs > 2;

    my ($w, $h, $cx, $cy, $R) = 760, 464, 380, 232, 200;
    my $n = +@programs;
    my ($min, $max) = @all.min.log10, (@all.max * 1.15).log10;
    my $lo = $min - 0.12 * ($max - $min);
    my sub rad($v) { $R * ($v.log10 - $lo) / ($max - $lo) }
    my sub angle($i) { -pi / 2 + $i * 2 * pi / $n }
    my sub at($i, $r) { ($cx + $r * cos(angle($i)), $cy + $r * sin(angle($i))) }

    my @rings = ($lo.ceiling .. $max.floor).map({ 10 ** $_ });
    my $grid = @rings.map({ qq[<circle cx="$cx" cy="$cy" r="{f1(rad($_))}" fill="none" stroke="#e3e3de"/>] }).join
             ~ qq[<circle cx="$cx" cy="$cy" r="$R" fill="none" stroke="#c9c9c1"/>];
    my @spots;
    for @programs.kv -> $i, $p {
        my ($x, $y)   = at($i, $R);
        my ($tx, $ty) = at($i, $R + 14);
        my $c = cos(angle($i));
        my $anchor = $c.abs < 0.1 ?? 'middle' !! $c > 0 ?? 'start' !! 'end';
        $grid ~= qq[<line x1="$cx" y1="$cy" x2="{f1($x)}" y2="{f1($y)}" stroke="#e3e3de"/>]
               ~ qq[<text x="{f1($tx)}" y="{f1($ty + 4)}" text-anchor="$anchor" font-size="11.5" fill="#45453d">{esc(short($p))}</text>];
        my ($ax, $ay) = at($i - 0.5, $R + 24);
        my ($bx, $by) = at($i + 0.5, $R + 24);
        @spots.push: qq[<path class="spot" d="M$cx {$cy}L{f1($ax)} {f1($ay)}L{f1($bx)} {f1($by)}Z" data-title="{esc(short($p))}" data-vals="{values-of(%run, $p, %run<engines>)}"/>];
    }
    my $shapes = @engines.map(-> $e {
        my @v = @programs.map({ wall-of(%run, $_, $e) });
        my @at = @v.kv.map(-> $i, $v { $v.defined ?? at($i, rad($v)).map({ f1($_) }).join(' ') !! Str });
        my $line = qq[fill="none" stroke="{colour($e)}" stroke-width="2" stroke-linejoin="round"{$e.ends-with('-exe') ?? ' stroke-dasharray="6 4"' !! ''}];
        # a program the engine did not answer leaves a gap in its outline
        my $path = @at.first({ !.defined }, :p)
            ?? (^$n).map(-> $i { my $j = ($i + 1) % $n; @at[$i].defined && @at[$j].defined ?? qq[<path d="M{@at[$i]}L{@at[$j]}" $line/>] !! '' }).join
            !! qq[<path d="M{@at.join('L')}Z" $line/>];
        qq[<g class="s" data-name="{esc($e)}">{$path}]
        ~ @v.kv.map(-> $i, $v { $v.defined ?? mark($e, colour($e), |at($i, rad($v)), 4.5) !! '' }).join ~ '</g>'
    }).join;
    my $labels = @rings.map(-> $t {
        my ($x, $y) = at(0.5, rad($t));
        qq[<text x="{f1($x)}" y="{f1($y + 4)}" text-anchor="middle" font-size="11" fill="#6c6c64" stroke="#fff" stroke-width="4" paint-order="stroke">{plain($t)} s</text>]
    }).join;
    frame(qq[<svg viewBox="0 0 $w $h" role="img" aria-label="Seconds for each program as a radial chart, log scale: nearer the centre is faster">{$grid}{$shapes}{$labels}{@spots.join}</svg>],
          legend(@engines, &colour))
}
