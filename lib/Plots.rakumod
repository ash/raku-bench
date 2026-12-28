unit module Plots;

# The site's charts. Of one run: a strip (each program a dot, one row per
# engine), a dot plot (each program a row) and a radial chart. Of a history:
# lines over time, and the same as a grid of small panels. All are plain SVG.
# site/charts.js adds hover and a switchable legend; the tables beside them
# carry the same numbers.

use Results;

sub esc(Str() $s) {
    $s.subst('&', '&amp;', :g).subst('<', '&lt;', :g).subst('>', '&gt;', :g).subst('"', '&quot;', :g)
}
sub f1($v --> Str) { $v.fmt('%.1f') }
sub short(Str $program --> Str) is export { $program.IO.basename.subst(/'.raku'$/, '') }
sub times($x --> Str) { $x.fmt($x >= 100 ?? '%.0f' !! $x >= 10 ?? '%.1f' !! '%.2f') ~ '×' }

# Seconds, then the second measure where there is one
sub both($s, $x, &say = &seconds --> Str) { say($s) ~ ' s' ~ ($x.defined ?? ' · ' ~ times($x) !! '') }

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

#| Hover text for one program: every engine's seconds and how many times faster
#| than the reference that is, or why it has none
sub values-of(%run, $p, @engines --> Str) {
    my $ref = %run<engines>[0];
    my $base = wall-of(%run, $p, $ref);
    @engines.map(-> $e {
        my $c = %run<cell>{$p}{$e};
        my $v = wall-of(%run, $p, $e);
        esc($e) ~ '=' ~ ($v.defined ?? both($v, $e ne $ref && $base.defined ?? $base / $v !! Num) !! esc($c ?? $c<verdict> !! 'not run'))
    }).join('|')
}

# An engine's mean seconds and how many times faster than the reference that
# is. An engine that answered too few for a mean has only the second, over the
# programs it shares with the reference.
sub means(%run, $e, @common) is export {
    my $s = mean-seconds(%run, $e, @common);
    my $x = $s.defined ?? speedup(%run, $e, 'wall', :programs(@common))[0] !! speedup(%run, $e, 'wall')[0];
    ($s, $x.defined && $x > 0 ?? $x !! Num)
}

#| One row per engine, one dot per program: its seconds, or how many times
#| faster than the reference it ran (`:ratio`, without a row for the reference).
#| The upright bar is the geometric mean over the programs all engines answered.
sub strip(%run, &colour, Bool :$ratio = False --> Str) is export {
    my $ref = %run<engines>[0];
    my @others = $ratio ?? %run<engines>.skip(1).list !! %run<engines>.list;
    my @common = common([%run,]);
    my %dots;
    for @others -> $e {
        %dots{$e} = %run<programs>.map(-> $p {
            my $a = wall-of(%run, $p, $ref);
            my $b = wall-of(%run, $p, $e);
            $b.defined && ($a.defined || !$ratio) ?? [ $p, $ratio ?? $a / $b !! $b ] !! Empty
        }).sort({ .[1], .[0] }).list;
    }
    my @all = @others.map({ |%dots{$_}.map(*[1]) });
    return '' unless @all;

    my ($w, $left, $right, $top) = 760, 104, 100, 22;
    my ($lo, $hi) = @all.min / 1.25, @all.max * 1.25;
    ($lo, $hi) = min($lo, 0.8), max($hi, 1.25) if $ratio;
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
            my ($s-mean, $x-mean) = means(%run, $e, @common);
            my $mean = $ratio ?? $x-mean !! $s-mean;
            my $mx = $mean.defined ?? f1(px($mean)) !! '';
            $s ~= qq[<line x1="$mx" x2="$mx" y1="{f1($y + 3)}" y2="{f1($y + $h - 3)}" stroke="{colour($e)}" stroke-width="7" stroke-opacity="0.22"/>] if $mx;
            $s ~= @placed.map(-> $q {
                my $p = $q[2][0];
                qq[<g class="pt" data-x="{f1($q[0])}" data-y="{f1($mid + 10 * $q[1])}" data-title="{esc(short($p))}" data-vals="{values-of(%run, $p, [$ref, $e].unique)}">{mark($e, colour($e), $q[0], $mid + 10 * $q[1], 4.5)}</g>]
            }).join;
            $s ~= qq[<text x="{$w - $right + 12}" y="{f1($mid - 1)}" font-size="14" font-weight="600" fill="#26261f">{$mean.defined && !$ratio ?? mean-of($mean) ~ ' s' !! $x-mean.defined ?? times($x-mean) !! '—'}</text>];
            my $second = !$ratio && $mean.defined && $e ne $ref ?? times($x-mean) ~ ' · ' !! '';
            $s ~= qq[<text x="{$w - $right + 12}" y="{f1($mid + 13)}" font-size="10.5" fill="#6c6c64">{$second}{$n} of {+%run<programs>}</text>];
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
        my $one = $ratio && $t == 1;
        qq[<line x1="$x" x2="$x" y1="$top" y2="{f1($y)}" stroke="{$one ?? '#26261f' !! '#e3e3de'}" stroke-width="{$one ?? 1.5 !! 1}"/>]
        ~ qq[<text x="$x" y="{f1($y + 16)}" text-anchor="middle" font-size="11" fill="#6c6c64">{plain($t)}{$ratio ?? '×' !! ' s'}</text>]
        ~ ($one ?? qq[<text x="$x" y="{$top - 8}" text-anchor="middle" font-size="11" fill="#26261f">{esc($ref)}</text>] !! '')
    }).join;
    frame(qq[<svg viewBox="0 0 $w {f1($y + 24)}" role="img" aria-label="{$ratio ?? "How many times faster than {esc($ref)} each engine ran each program" !! 'Seconds each engine took for each program, on a log scale'}">{$grid}{@rows.join}</svg>])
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

# ---- histories ----

# Days since the epoch, from a results file's stamp, 2026-12-21T19-30-22
sub day-of(%run --> Num) {
    my ($date, $time) = %run<stamp>.split('T');
    my ($h, $m, $s) = $time.split('-').map(+*);
    (Date.new($date).daycount + ($h * 3600 + $m * 60 + $s) / 86400).Num
}
sub when-of(%run --> Str) is export { "{%run<date>} {%run<stamp>.substr(11, 5).subst('-', ':')}" }

# Round numbers for an axis: steps of 1, 2 or 5 where it is short, and the
# powers of ten where it is a long log one
sub round-ticks($lo, $hi, Bool :$log = True) {
    return ticks($lo, $hi) if $log && $hi / $lo > 5;
    my $rough = ($hi - $lo) / 4;
    my $ten = 10 ** $rough.log10.floor;
    my $step = $ten * ((1, 2, 5).first({ $_ * $ten >= $rough }) // 10);
    (($lo / $step).ceiling .. ($hi / $step).floor).map(* * $step)
}
sub brief($v --> Str) { $v >= 100 ?? $v.fmt('%.0f') !! $v.fmt('%.4g') }

# The runs of a history that other work disturbed, as stretches of neighbours
sub busy-stretches(%h --> List) {
    my @out;
    for %h<runs>.list.kv -> $i, %r {
        next unless busy(%r);
        if @out && @out.tail[1] == $i - 1 { @out.tail[1] = $i } else { @out.push: [ $i, $i ] }
    }
    @out.list
}

# A grey band behind them, for the charts in seconds
sub busy-bands(%h, &px, $y, $height, $size --> Str) {
    busy-stretches(%h).map(-> $b {
        my ($a, $z) = px($b[0]) - 6, px($b[1]) + 6;
        qq[<rect x="{f1($a)}" y="{f1($y)}" width="{f1($z - $a)}" height="{f1($height)}" fill="#efeee8"/>]
        ~ qq[<text x="{f1($z + 3)}" y="{f1($y + $height - 4)}" font-size="$size" fill="#8a8a83">busy</text>]
    }).join
}

# The lines of one history inside a box. `values` has a list per engine, one
# value per run; the x axis is time, so runs of one evening sit together. In
# seconds a line from or to a run on a busy machine is pale: its slope is
# mostly the machine's.
sub draw-lines(%h, @engines, &colour, &px, &py, :$r, Bool :$seconds = False --> Str) {
    my @pale = %h<runs>.map({ $seconds && busy($_) });
    @engines.map(-> $e {
        my @v = %h<values>{$e}.list;
        my @at = (^@v).grep({ @v[$_].defined }).map({ [ px($_), py(@v[$_]), @pale[$_] ] });
        my sub path(@p, $pale) {
            qq[<polyline points="{@p.map({ f1(.[0]) ~ ',' ~ f1(.[1]) }).join(' ')}" fill="none" stroke="{colour($e)}" stroke-width="2" stroke-linejoin="round"{$pale ?? ' stroke-opacity="0.35"' !! ''}{$e.ends-with('-exe') ?? ' stroke-dasharray="6 4"' !! ''}/>]
        }
        my $line = '';
        if @at > 1 {
            my @part = @at[0],;
            for 1 ..^ @at -> $i {
                @part.push: @at[$i];
                my $pale = @at[$i - 1][2] || @at[$i][2];
                my $next = $i + 1 < @at ?? (@at[$i][2] || @at[$i + 1][2]) !! !$pale;
                if $pale != $next { $line ~= path(@part, $pale); @part = @at[$i],; }
            }
        }
        # a small panel marks only where a line ends
        my @marks = $r >= 4 ?? @at !! @at.tail(1);
        qq[<g class="s" data-name="{esc($e)}">{$line}{@marks.map({ mark($e, colour($e), .[0], .[1], $r) }).join}</g>]
    }).join
}

# A value of a history in words
sub shown($v, Str $unit, $x = Num --> Str) { $unit eq '×' ?? times($v) !! $unit eq ' s' ?? both($v, $x, &mean-of) !! ~$v }

# One upright band per run to point at, reaching halfway to its neighbours
sub bands(%h, @engines, &px, $left, $right, $y, $height, Str $unit, Str $title = '' --> Str) {
    my @runs = %h<runs>.list;
    (^@runs).map(-> $i {
        my $a = $i == 0       ?? $left  !! (px($i - 1) + px($i)) / 2;
        my $b = $i == @runs - 1 ?? $right !! (px($i) + px($i + 1)) / 2;
        my $vals = @engines.map(-> $e {
            my $v = %h<values>{$e}[$i];
            esc($e) ~ '=' ~ ($v.defined ?? shown($v, $unit, (%h<ratios>{$e} // [])[$i]) !! '–')
        }).join('|');
        my $note = ((%h<marks> // {}){$i}, ('busy machine' if $unit eq ' s' && busy(@runs[$i]))).grep(*.defined).join(', ');
        qq[<rect class="spot" x="{f1($a)}" y="{f1($y)}" width="{f1(max($b - $a, 0))}" height="{f1($height)}" data-title="{esc(($title, when-of(@runs[$i]), $note).grep(*.chars).join(', '))}" data-vals="$vals"/>]
    }).join
}

sub x-scale(%h, $left, $right) {
    my @t = %h<runs>.map({ day-of($_) });
    my ($from, $to) = @t[0], @t[*-1];
    -> $i { $to > $from ?? $left + ($right - $left) * (@t[$i] - $from) / ($to - $from) !! ($left + $right) / 2 }
}

# The engines that have a value somewhere in these histories, for the legend
sub drawn(@h, @engines) { @engines.grep(-> $e { @h.first({ .<values>{$e}.first(*.defined).defined }) }).list }

sub defined-values(%h, @engines) { @engines.map(-> $e { |%h<values>{$e}.grep(*.defined) }) }

# The ends of a log axis for ratios. It never closes in on 1 by less than a
# tenth either way, so that the noise of a run does not look like a change.
sub ratio-ends(@all) { min(@all.min / 1.06, 0.9), max(@all.max * 1.06, 1.1) }

# The same for seconds, which are never drawn over less than a factor of two
sub second-ends(@all) {
    my $spare = max(1.12, (2 / (@all.max / @all.min)).sqrt);
    @all.min / $spare, @all.max * $spare
}

#| Lines over time, one per engine. `%h` has `runs` (oldest first), `values`
#| (per engine, one per run) and `marks` (run index to a note, drawn dashed).
#| Seconds (`unit` is ' s') and ratios (×) get a log axis, a count one from 0 to
#| `$of`. With seconds, `ratios` in `%h` is the second measure.
sub timeline(%h, @all-engines, &colour, Str :$unit = '×', :$of, Str :$label = '' --> Str) is export {
    my @engines = drawn([%h,], @all-engines);
    my @all = defined-values(%h, @engines);
    return '' unless @all;
    my $seconds = $unit eq ' s';
    my $log = $seconds || $unit eq '×';
    my ($w, $h, $left, $right, $top, $bottom) = 760, 250, 46, ($seconds ?? 172 !! 128), 14, 28;
    my ($lo, $hi) = $seconds ?? second-ends(@all) !! $log ?? ratio-ends(@all) !! (0, max($of // 0, @all.max) * 1.04);
    my &px = x-scale(%h, $left + 8, $w - $right - 8);
    my $deep = $h - $top - $bottom;
    my &py = $log ?? -> $v { $top + $deep * (1 - ($v / $lo).log / ($hi / $lo).log) }
                  !! -> $v { $top + $deep * (1 - $v / $hi) };

    my $grid = $seconds ?? busy-bands(%h, &px, $top, $deep, 11) !! '';
    $grid ~= round-ticks($lo, $hi, :$log).map(-> $t {
        my $y = f1(py($t));
        my $one = $unit eq '×' && ($t - 1).abs < 1e-9;
        qq[<line x1="$left" x2="{$w - $right}" y1="$y" y2="$y" stroke="{$one ?? '#8a8a83' !! '#e3e3de'}"/>]
        ~ qq[<text x="{$left - 7}" y="{f1($y + 4)}" text-anchor="end" font-size="11" fill="#6c6c64">{brief($t)}{$unit}</text>]
    }).join;
    # dates from the newest back, leaving out one that has no room
    my $free = $w;
    for (^%h<runs>).reverse -> $i {
        next if px($i) > $free;
        $free = px($i) - 74;
        $grid ~= qq[<text x="{f1(px($i))}" y="{$h - 8}" text-anchor="middle" font-size="11" fill="#6c6c64">{%h<runs>[$i]<date>}</text>];
    }
    for (%h<marks> // {}).keys -> $i {
        my $x = f1(px(+$i));
        $grid ~= qq[<line x1="$x" x2="$x" y1="$top" y2="{$h - $bottom}" stroke="#c9a227" stroke-dasharray="3 3"/>];
    }
    # A line is named at its end where there is room, and counts that are the
    # same share a name; the legend has them all
    my @ends = @engines.map(-> $e { [ $e, %h<values>{$e}.grep(*.defined).tail ] }).grep(*[1].defined).list;
    unless $log {
        @ends = @ends.map(*[1]).unique.map(-> $v {
            my @same = @ends.grep(*[1] == $v).map(*[0]);
            [ @same == 1 ?? @same[0] !! "{+@same} engines", $v ]
        }).list;
    }
    # names that would overlap move apart, down first and then up from the bottom
    @ends = @ends.sort({ py(.[1]) }).list;
    my @y = @ends.map({ py(.[1]) });
    for 1 ..^ @y -> $i { @y[$i] = max(@y[$i], @y[$i - 1] + 13) }
    @y[*-1] = min(@y[*-1], $h - $bottom) if @y;
    for (0 ..^ @y - 1).reverse -> $i { @y[$i] = min(@y[$i], @y[$i + 1] - 13) }
    my $names = @ends.kv.map(-> $i, $n {
        my $x = (%h<ratios>{$n[0]} // []).grep(*.defined).tail;
        my $said = $seconds
            ?? qq[<tspan font-weight="600" fill="#26261f">{mean-of($n[1])} s</tspan>{$x.defined ?? ' · ' ~ times($x) !! ''}]
            !! qq[<tspan font-weight="600" fill="#26261f">{shown($n[1], $unit)}</tspan>];
        qq[<text x="{$w - $right + 4}" y="{f1(@y[$i] + 4)}" font-size="11.5" fill="#45453d">{esc($n[0])} {$said}</text>]
    }).join;
    frame(qq[<svg viewBox="0 0 $w $h" role="img" aria-label="{esc($label)}">{$grid}{draw-lines(%h, @engines, &colour, &px, &py, :r(4.5), :$seconds)}{$names}{bands(%h, @engines, &px, $left, $w - $right, $top, $deep, $unit)}</svg>],
          legend(@engines, &colour))
}

#| Many histories in seconds side by side, each on its own log scale. Each has
#| a `title`, `runs`, `values` and `ratios`, as in timeline.
sub panels(@h, @all-engines, &colour, Int :$columns = 3, :$deep = 130, Str :$label = '' --> Str) is export {
    my @engines = drawn(@h, @all-engines);
    my @all = @h.map({ |defined-values($_, @engines) });
    return '' unless @all;
    my ($w, $left, $gap, $head) = 760, 44, 52, 22;   # the gap has the scale of the next one
    my $foot = 26;
    my $wide = ($w - $left - $gap * ($columns - 1)) / $columns;
    my $tall = $head + $deep + $foot;
    my $svg = @h.kv.map(-> $i, %h {
        my $x0 = $left + ($i % $columns) * ($wide + $gap);
        my $y0 = ($i div $columns) * $tall + $head;
        my @mine = defined-values(%h, @engines);
        my ($lo, $hi) = @mine ?? second-ends(@mine) !! (0.1, 1);
        my @ticks = round-ticks($lo, $hi).list;
        my &px = x-scale(%h, $x0 + 6, $x0 + $wide - 6);
        my &py = -> $v { $y0 + $deep * (1 - ($v / $lo).log / ($hi / $lo).log) };
        my $grid = busy-bands(%h, &px, $y0, $deep, 10) ~ @ticks.map(-> $t {
            my $y = f1(py($t));
            qq[<line x1="{f1($x0)}" x2="{f1($x0 + $wide)}" y1="$y" y2="$y" stroke="#e3e3de"/>]
            ~ qq[<text x="{f1($x0 - 5)}" y="{f1($y + 3.5)}" text-anchor="end" font-size="10" fill="#6c6c64">{brief($t)} s</text>]
        }).join;
        for (%h<marks> // {}).keys -> $m {
            my $x = f1(px(+$m));
            $grid ~= qq[<line x1="$x" x2="$x" y1="{f1($y0)}" y2="{f1($y0 + $deep)}" stroke="#c9a227" stroke-dasharray="3 3"/>];
        }
        $grid ~= qq[<text x="{f1($x0)}" y="{f1($y0 + $deep + 15)}" font-size="10.5" fill="#6c6c64">{%h<runs>[0]<date>}</text>]
               ~ qq[<text x="{f1($x0 + $wide)}" y="{f1($y0 + $deep + 15)}" text-anchor="end" font-size="10.5" fill="#6c6c64">{%h<runs>.tail<date>}</text>];
        qq[<text x="{f1($x0)}" y="{f1($y0 - 7)}" font-size="12.5" fill="#26261f">{esc(%h<title>)}</text>]
        ~ $grid ~ draw-lines(%h, @engines, &colour, &px, &py, :r(3), :seconds)
        ~ bands(%h, @engines, &px, $x0, $x0 + $wide, $y0 - $head + 4, $deep + $head - 4, ' s', %h<title>)
    }).join;
    my $h = ceiling(@h / $columns) * $tall;
    frame(qq[<svg viewBox="0 0 $w $h" role="img" aria-label="{esc($label)}">{$svg}</svg>], legend(@engines, &colour))
}

my @MONTHS = <Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec>;
sub day-name(Str $date --> Str) { my ($, $m, $d) = $date.split('-'); "@MONTHS[$m - 1] {+$d}" }

#| A chart per program, two in a row, each on its own log scale. A program has a
#| `title` and `parts`, the stretches of its history that were measured in one
#| way. A part has a `name`, its `points` (each a `date`, a `build` and whether
#| the machine was `busy`), and `values` and `ratios` per engine. The points are
#| evenly spaced, and no line crosses from one part to the next.
sub stories(@programs, @all-engines, &colour, Str :$label = '' --> Str) is export {
    my sub values-in(%p, @e) { %p<parts>.map(-> %part { |@e.map({ |(%part<values>{$_} // []).grep(*.defined) }) }) }
    my @engines = @all-engines.grep(-> $e { @programs.first({ values-in($_, [$e]).elems }) }).list;
    return '' unless @engines;
    my ($w, $left, $gap, $head, $deep, $foot) = 760, 46, 54, 34, 150, 34;
    my $wide = ($w - $left - $gap) / 2;
    my $tall = $head + $deep + $foot;
    my $svg = @programs.kv.map(-> $i, %p {
        my $x0 = $left + ($i % 2) * ($wide + $gap);
        my $y0 = ($i div 2) * $tall + $head;
        my @all = values-in(%p, @engines);
        my ($lo, $hi) = @all ?? second-ends(@all) !! (0.1, 1);
        my &py = -> $v { $y0 + $deep * (1 - ($v / $lo).log / ($hi / $lo).log) };
        my $under = '';                    # the grey of busy runs, below the grid
        my $s = qq[<text x="{f1($x0)}" y="{f1($y0 - 18)}" font-size="13" font-weight="600" fill="#26261f">{esc(%p<title>)}</text>];
        $s ~= round-ticks($lo, $hi).map(-> $t {
            my $y = f1(py($t));
            qq[<line x1="{f1($x0)}" x2="{f1($x0 + $wide)}" y1="$y" y2="$y" stroke="#e3e3de"/>]
            ~ qq[<text x="{f1($x0 - 5)}" y="{f1($y + 3.5)}" text-anchor="end" font-size="10" fill="#6c6c64">{brief($t)} s</text>]
        }).join;

        # a short part still gets the room its name needs
        my @parts = %p<parts>.list;
        my $least = @parts == 1 ?? $wide !! 52;
        my $long = @parts.map({ +.<points> }).sum;
        my @w = @parts.map({ max($least, $wide * .<points> / $long) });
        my $over = @w.sum - $wide;
        my $big = @w.first(@w.max, :k);
        @w[$big] -= $over;

        my $x = $x0;
        for @parts.kv -> $k, %part {
            my @pts = %part<points>.list;
            my ($from, $slot) = $x, @w[$k] / @pts;
            my &px = -> $n { $from + ($n + 0.5) * $slot };
            for @pts.kv -> $n, %pt {
                $under ~= qq[<rect x="{f1($from + $n * $slot)}" y="{f1($y0)}" width="{f1($slot)}" height="$deep" fill="#efeee8"/>] if %pt<busy>;
            }
            $s ~= qq[<line x1="{f1($from)}" x2="{f1($from)}" y1="{f1($y0 - 12)}" y2="{f1($y0 + $deep)}" stroke="#8a8a83" stroke-dasharray="2 3"/>] if $k;
            $s ~= qq[<text x="{f1($from + ($k ?? 4 !! 0))}" y="{f1($y0 - 4)}" font-size="9.5" fill="#6c6c64">{esc(%part<name>)}</text>] if @parts > 1;
            $s ~= qq[<text x="{f1($from + ($k ?? 4 !! 0))}" y="{f1($y0 + $deep + 14)}" font-size="10" fill="#6c6c64">{day-name(@pts[0]<date>)}</text>];
            $s ~= @engines.map(-> $e {
                my @v = (%part<values>{$e} // []).list;
                my @at = (^@pts).grep({ @v[$_].defined });
                # a build that was not timed leaves a gap
                my @runs;
                for @at -> $n { @runs && @runs.tail.tail == $n - 1 ?? @runs.tail.push($n) !! @runs.push([ $n ]) }
                my $line = @runs.grep(* > 1).map(-> @r {
                    qq[<polyline points="{@r.map({ f1(px($_)) ~ ',' ~ f1(py(@v[$_])) }).join(' ')}" fill="none" stroke="{colour($e)}" stroke-width="1.8" stroke-linejoin="round"{$e.ends-with('-exe') ?? ' stroke-dasharray="5 3"' !! ''}/>]
                }).join;
                my @marked = @pts <= 10 ?? @at !! (|@runs.grep(* == 1).map(*[0]), |@at.tail(1)).unique;
                qq[<g class="s" data-name="{esc($e)}">{$line}{@marked.map({ mark($e, colour($e), px($_), py(@v[$_]), 3) }).join}</g>]
            }).join;
            $s ~= @pts.kv.map(-> $n, %pt {
                my @said = @engines.grep({ (%part<values>{$_} // [])[$n].defined });
                my $vals = @said.map(-> $e { esc($e) ~ '=' ~ both(%part<values>{$e}[$n], (%part<ratios>{$e} // [])[$n], &mean-of) }).join('|');
                my $title = (%p<title>, %pt<date>, %pt<build>, %part<name>, ('busy machine' if %pt<busy>)).grep(*.chars).join(', ');
                $vals ?? qq[<rect class="spot" x="{f1($from + $n * $slot)}" y="{f1($y0)}" width="{f1($slot)}" height="$deep" data-title="{esc($title)}" data-vals="$vals"/>] !! ''
            }).join;
            $x += @w[$k];
        }
        $under ~ $s
    }).join;
    my $h = ceiling(@programs / 2) * $tall;
    frame(qq[<svg viewBox="0 0 $w $h" role="img" aria-label="{esc($label)}">{$svg}</svg>], legend(@engines, &colour)).subst('chart plot', 'chart plot tall')
}
