# Builds bench.raku.online from results/: a static site, one front page and one
# page per run. No chart library and nothing fetched; a small script adds
# hover and a switchable legend to the charts, which read without it too.
#
#   raku tools/site.raku [--out=site-build] [--results=DIR]
#
# The look and the line charts are those of eye.raku.online (ash/raku-eye); the
# charts of a single run are lib/Plots.rakumod's.

use lib $*PROGRAM.absolute.IO.parent.parent.add('lib').Str;
use Results;
use Plots;

my $here = $*PROGRAM.absolute.IO.parent.parent;
my $repo = 'https://github.com/ash/raku-bench';

sub esc(Str() $s) {
    $s.subst('&', '&amp;', :g).subst('<', '&lt;', :g).subst('>', '&gt;', :g).subst('"', '&quot;', :g)
}

# One line chart: x is the row index, labelled with dates; several series; and
# vertical dashed markers where the environment changed under the series.
#
# The markup carries its own geometry (data-padl/-padr/-w/-dates) so the
# crosshair can map a pointer back to a data index without re-deriving it, and
# each series is a <g class="s"> the legend can switch off. With scripting off
# the <title> children still answer a hover, one point at a time.
my $chart-n = 0;
sub chart(@dates, @series, :@marks = (), :$w = 680, :$h = 200, :$ymin is copy, :$ymax is copy, :$unit = '') {
    my $n = +@dates;
    return '<p class="thin">no data yet</p>' unless $n && @series;
    my ($padl, $padr, $padt, $padb) = 46, 10, 8, 22;
    my @all = @series.map({ .<values>.grep(*.defined) }).flat;
    return '<p class="thin">no data yet</p>' unless @all;
    $ymin //= @all.min;
    $ymax //= @all.max;
    if $ymax - $ymin < 1e-9 { $ymin -= 1; $ymax += 1 }
    my $span = $ymax - $ymin;
    my $floor = @all.min;
    $ymin -= $span * 0.08;
    $ymax += $span * 0.08;
    # ratios and counts do not go negative; the breathing room below the lowest
    # point should not invent an axis label that cannot happen
    $ymin = 0 if $ymin < 0 && $floor >= 0;
    my sub px($i) { $n == 1 ?? ($w + $padl - $padr) / 2 !! $padl + ($w - $padl - $padr) * $i / ($n - 1) }
    my sub py($v) { $padt + ($h - $padt - $padb) * (1 - ($v - $ymin) / ($ymax - $ymin)) }
    my $id = 'c' ~ $chart-n++;
    my @svg;
    @svg.push: qq[<svg viewBox="0 0 $w $h" role="img" style="width:100%;max-width:{$w}px"]
             ~ qq[ data-padl="$padl" data-padr="$padr" data-w="$w" data-unit="{esc($unit)}"]
             ~ qq[ data-dates="{esc(@dates.join('|'))}">];
    # A flat integer series (1608 twice) rounds five gridlines to three distinct
    # labels; a repeated one is noise, so the line stays and the text goes.
    my $last-label = '';
    for ^5 -> $g {
        my $v = $ymin + ($ymax - $ymin) * $g / 4;
        my $y = sprintf('%.1f', py($v));
        @svg.push: qq[<line x1="$padl" y1="$y" x2="{$w - $padr}" y2="$y" stroke="#e3e3de" stroke-width="1"/>];
        my $label = sprintf($v >= 1000 ?? '%.0f' !! '%.3g', $v) ~ $unit;
        next if $label eq $last-label;
        $last-label = $label;
        @svg.push: qq[<text x="{$padl - 6}" y="{$y + 3.5}" text-anchor="end" font-size="10" fill="#8a8a83">{$label}</text>];
    }
    my $step = ($n / 7).ceiling max 1;
    for ^$n -> $i {
        next unless $i %% $step || $i == $n - 1;
        @svg.push: qq[<text x="{sprintf('%.1f', px($i))}" y="{$h - 6}" text-anchor="{$n > 1 && $i == $n - 1 ?? 'end' !! 'middle'}" font-size="9" fill="#8a8a83">{@dates[$i].substr(2)}</text>];
    }
    # A <title> belongs to its own element: as a bare child of <svg> it became
    # the tooltip for the entire chart instead of the marker it described.
    for @marks -> $m {
        my $x = sprintf('%.1f', px($m<i>));
        @svg.push: qq[<g class="mark" data-i="{$m<i>}" data-text="{esc($m<text>)}">]
                 ~ qq[<line x1="$x" y1="$padt" x2="$x" y2="{$h - $padb}" stroke="#c9a227" stroke-width="1" stroke-dasharray="3,3"/>]
                 ~ qq[<title>{esc($m<text>)}</title></g>];
    }
    @svg.push: qq[<line class="guide" x1="0" y1="$padt" x2="0" y2="{$h - $padb}" stroke="#26261f" stroke-width="1" opacity="0.28" style="display:none"/>];
    for @series -> %s {
        my @defined = (^$n).grep({ %s<values>[$_].defined });
        my @pts = @defined.map({ sprintf('%.1f,%.1f', px($_), py(%s<values>[$_])) });
        @svg.push: qq[<g class="s" data-name="{esc(%s<name>)}" data-color="{%s<color>}">];
        if @pts > 1 {
            @svg.push: qq[<polyline points="{@pts.join(' ')}" fill="none" stroke="{%s<color>}" stroke-width="2"/>];
        }
        for @defined -> $i {
            @svg.push: qq[<circle data-i="$i" data-v="{sprintf('%.4g', %s<values>[$i])}" cx="{sprintf('%.1f', px($i))}" cy="{sprintf('%.1f', py(%s<values>[$i]))}" r="2.6" fill="{%s<color>}"><title>{@dates[$i]}: {sprintf('%.4g', %s<values>[$i])}$unit — {esc(%s<name>)}</title></circle>];
        }
        @svg.push: '</g>';
    }
    # last, so it is the element the pointer actually lands on
    @svg.push: qq[<rect class="hit" x="$padl" y="$padt" width="{$w - $padl - $padr}" height="{$h - $padt - $padb}" fill="transparent"/>];
    @svg.push: '</svg>';
    my $legend = @series.map({
        qq[<button type="button" class="key" aria-pressed="true"><span class="swatch" style="background:{.<color>}"></span>{esc(.<name>)}</button>]
    }).join(' ');
    my $allnone = @series > 3
        ?? qq[<span class="acts"><button type="button" class="mini" data-act="all">all</button><button type="button" class="mini" data-act="none">none</button></span>]
        !! '';
    # {…} rather than $legend$allnone: `$allnone</div>` is a hash subscript
    qq[<div class="chart" id="$id">{@svg.join("\n")}<div class="legend">{$legend}{$allnone}</div></div>]
}

# A colour per engine that is the same on every page and in every chart: the
# known ones by name, any other by its place among the others
my %colour = rakudo => '#26261f', rakupp => '#1d62a0', rakupp-exe => '#8b5cd6',
             mutsu => '#c8500f', microraku => '#1f8a5b';
my @order = <rakudo rakupp rakupp-exe mutsu microraku>;
my @spare = '#9a7d1f', '#be185d', '#0f766e';
sub colour(Str $e) { %colour{$e} //= @spare[(%colour.elems - 5) % @spare] }

sub fmt-x($x) { $x.defined && $x ~~ Real && $x > 0 ?? ($x >= 10 ?? $x.fmt('%.0f') !! $x.fmt('%.2g').subst(/'e'.*/, '')) ~ '×' !! '—' }
sub x2($x)   { $x.defined && $x ~~ Real && $x > 0 ?? $x.fmt($x >= 10 ?? '%.1f' !! '%.2f') ~ '×' !! '—' }

sub page(Str $title, Str $body, Str :$base = '') {
    my $css = $here.add('site/style.css').slurp;
    my $js  = $here.add('site/charts.js').slurp;
    qq:to/END/;
    <!DOCTYPE html>
    <html lang="en"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>{esc($title)}</title>
    <style>
    $css
    </style></head><body>
    $body
    <footer>Made by <a href="$repo">raku-bench</a> from the files in its <code>results/</code>.
    <a href="{$base}index.html">The front page</a>.</footer>
    <script>
    $js
    </script>
    </body></html>
    END
}

sub run-page(%r --> Str) { "runs/{%r<machine>}/{%r<stamp>}-{%r<suite>}.html" }

# What one run says, in one row per engine
sub summary-rows(%r) {
    my %t = tally(%r);
    my $n = +%r<programs>;
    %r<engines>.map(-> $e {
        my %v = %t{$e} // %();
        if %r<check> eq 'output' {
            my ($w, $nw) = speedup(%r, $e, 'wall');
            my ($i)      = speedup(%r, $e, 'instr');
            my $right = (%v<same> // 0) + (%v<close> // 0);
            my $open  = %v<unchecked> // 0;
            [ $e, $right, $open, $n - $right - $open, x2($w), x2($i), $nw ]
        }
        else {
            my $counted = $n - (%v<excluded> // 0);
            [ $e, "{%v<pass> // 0} of $counted", '', '', '' ]
        }
    })
}

# what an engine that compiles each program did with them
sub build-line(%r, Str $e --> Str) {
    my %b = builds(%r, $e);
    return '' unless %b;
    my @parts = <native bundled uncompiled>.grep({ %b{$_} }).map({ "{%b{$_}} $_" });
    "{@parts.join(', ')}; building took {(%b<seconds> // 0).fmt('%.0f')} s in all"
}

sub engines-list(%r) {
    '<div class="engines">' ~ %r<engines>.map({
        my $b = build-line(%r, $_);
        qq[<span class="swatch" style="background:{colour($_)}"></span><b>{esc($_)}</b> <code>{esc(%r<about>{$_})}</code>{$b ?? " — $b" !! ''}]
    }).join('<br>') ~ '</div>'
}

sub notes(%r) {
    %r<notes> ?? '<div class="notes">' ~ %r<notes>.map({ "<p>{esc($_)}</p>" }).join ~ '</div>' !! ''
}

my $STRIP-SAYS = '<p class="sub">Each mark is a program: how many times faster than Rakudo it ran, by seconds. Left of 1× is slower. The wide bar and the number on the right are the geometric mean.</p>';

# Anton Antonov plots his benchmarks this way, so his suite gets one too
sub the-radial(%r --> Str) {
    return '' unless %r<suite> eq 'fieldwork';
    '<h3>All programs at once</h3><p class="sub">Each spoke is a program, and the distance from the centre is its seconds on a log scale: the smaller the outline, the faster the engine. The shape is the one Anton Antonov draws.</p>'
    ~ radial(%r, &colour)
}

# What moved since the run of this suite before it
sub since-section(%old, %new --> Str) {
    my @c = changes(%old, %new);
    return '' unless @c;
    my $speed = %new<check> eq 'output';
    my $left-out = (%old<programs>.list, |%new<programs>.list).flat.unique.elems - shared(%old, %new);
    my $rows = @c.map({
        my @moved = .<moved>.head(6).map({ "{esc(short(.[0]))} {change(.[1])}" });
        @moved.push: "and {.<moved> - 6} more" if .<moved> > 6;
        @moved.append: .<verdicts>.head(6).map({ "{esc(short(.[0]))}: {esc(.[1])} → {esc(.[2])}" });
        @moved.push: "and {.<verdicts> - 6} more verdicts" if .<verdicts> > 6;
        qq[<tr><td>{esc(.<engine>)}</td><td>{.<same-build> ?? 'the same' !! 'another'}</td>]
        ~ ($speed ?? qq[<td class="num">{change(.<instr>)}</td><td class="num">{change(.<wall>)}</td><td class="num">{.<n>}</td>] !! '')
        ~ qq[<td>{@moved.join(', ') || '—'}</td></tr>]
    }).join;
    qq:to/END/;
    <h2>Since the run before</h2>
    <p class="sub">Against <a href="../../{run-page(%old)}">{when-of(%old)}</a>, on the programs that are the same in both{$left-out ?? " ($left-out left out: new, gone or edited)" !! ''}.{$speed ?? ' Less is faster. Where the build is the same, the change shows how far the figures move by themselves. The last column has the programs that moved by more than 5% in instructions.' !! ''}</p>
    <div class="scroll"><table><thead><tr><th>engine</th><th>build</th>{$speed ?? '<th class="num">instructions</th><th class="num">seconds</th><th class="num">programs</th>' !! ''}<th>what moved</th></tr></thead><tbody>{$rows}</tbody></table></div>
    END
}

sub when-of(%r --> Str) { "{%r<date>} {%r<stamp>.substr(11, 5).subst('-', ':')}" }

# Every run of a suite on a machine, the newest first, each with its page
sub all-runs(@history, @engines, &speed-of --> Str) {
    my $speed = @history.tail<check> eq 'output';
    my $rows = @history.reverse.map(-> %r {
        qq[<tr><td><a href="{run-page(%r)}">{when-of(%r)}</a></td>] ~ @engines.map(-> $e {
            my $v = !(%r<about>{$e}:exists) ?? '—' !! $speed ?? x2(speed-of(%r, $e)) !! (tally(%r){$e}<pass> // 0);
            qq[<td class="num">{$v}</td>]
        }).join ~ '</tr>'
    }).join;
    my $head = @engines.map({ qq[<th class="num">{esc($_)}</th>] }).join;
    qq[<details><summary>All {+@history} runs</summary><p class="sub">{$speed ?? 'Speed by instructions, as in the chart.' !! 'Programs passed.'} Times are UTC.</p><div class="scroll"><table><thead><tr><th>run</th>{$head}</tr></thead><tbody>{$rows}</tbody></table></div></details>]
}

sub the-run(%r, %before? --> Str) {
    my @names = %r<engines>.list;
    my %t = tally(%r);
    my @verdicts = @VERDICTS.grep({ my $v = $_; @names.first({ %t{$_}{$v} }) });
    my $tally = '<div class="scroll"><table><thead><tr><th></th>'
        ~ @verdicts.map({ qq[<th class="num">{$_}</th>] }).join ~ '</tr></thead><tbody>'
        ~ @names.map(-> $e { "<tr><td>{esc($e)}</td>" ~ @verdicts.map({ qq[<td class="num">{%t{$e}{$_} // 0}</td>] }).join ~ '</tr>' }).join
        ~ '</tbody></table></div>';

    my $programs = '';
    if %r<check> eq 'output' {
        my $rows = %r<programs>.map(-> $p {
            "<tr><td>{esc($p.IO.basename.subst(/'.raku'$/, ''))}</td>" ~ @names.map(-> $e {
                my $c = %r<cell>{$p}{$e};
                !$c ?? '<td class="num dim">—</td>'
                    !! answered($c<verdict>)
                        ?? qq[<td class="num" title="{($c<instr> / 1e9).fmt('%.2f')} billion instructions, {($c<kib> / 1024).fmt('%.0f')} MB{$c<build> ?? ", built in {seconds($c<build-wall>)} s" !! ''}">{seconds($c<wall>)}{$c<verdict> eq 'unchecked' ?? ' ?' !! ''}{($c<build> // '') eq 'bundled' ?? ' b' !! ''}</td>]
                        !! qq[<td class="num bad">{esc($c<verdict>)}</td>]
            }).join ~ '</tr>'
        }).join("\n");
        $programs = qq:to/END/;
        {the-radial(%r)}
        <h2>Speed, program by program</h2>
        $STRIP-SAYS
        {strip(%r, &colour)}
        <h2>Seconds, program by program</h2>
        <p class="sub">The scale is logarithmic. Point at a row for its numbers.</p>
        {dots(%r, &colour)}
        <h2>Each program</h2>
        <p class="sub">Median seconds of the runs. A program that gave no right answer has no time. <code>?</code>: the answer could not be checked, because the reference prints nothing or something different each time. Point at a time for instructions and memory.{%r<engines>.first({ builds(%r, $_) }) ?? ' <code>b</code>: the compiler bundled its interpreter into the binary, because it cannot compile that program yet.' !! ''}{%r<overhead> ?? " Starting and timing a program adds %r<overhead> s to each." !! ''}</p>
        <div class="scroll"><table><thead><tr><th>program</th>{@names.map({ qq[<th class="num">{esc($_)}</th>] }).join}</tr></thead><tbody>
        $rows
        </tbody></table></div>
        END
    }

    my $load = %r<load-min>.defined ?? ", load {%r<load-min>} to {%r<load-max>}" !! '';
    page("{%r<title>} — {%r<date>}", qq:to/END/, :base('../../'));
    <h1>{esc(%r<title>)}</h1>
    <p class="sub">{%r<date>} on <b>{esc(%r<machine>)}</b> ({esc((%r<hardware>, %r<system>).grep(*.defined).join('; '))}{$load}). Programs at commit <code>{esc(%r<commit>)}</code>. <a href="$repo/blob/main/results/{%r<machine>}/{%r<file>.basename}">The raw file</a>.</p>
    {notes(%r)}
    {engines-list(%r)}
    {%before ?? since-section(%before, %r) !! ''}
    <h2>Verdicts</h2>
    $tally
    $programs
    END
}

sub MAIN(Str :$out = 'site-build', Str :$results = ~$here.add('results')) {
    my $o = $out.IO;
    mkdir $o;
    my @runs = $results.IO.dir.grep(*.d).sort.map({ |.dir.grep(*.ends-with('.tsv')).sort }).map({ read-run($_) });
    note "site: left out, not a full run: {.<file>.basename}" for @runs.grep({ !.<full> });
    @runs .= grep(*<full>);
    # the reference first, then every engine in the same order on every page
    for @runs -> %r {
        my @e = %r<engines>.list;
        %r<engines> = [ @e[0], |@e.skip(1).sort({ @order.first($_, :k) // 99, $_ }) ];
    }

    for @runs -> %r {
        my $f = $o.add(run-page(%r));
        mkdir $f.parent;
        my $before = @runs.grep({ .<machine> eq %r<machine> && .<suite> eq %r<suite> && .<stamp> lt %r<stamp> }).tail;
        $f.spurt($before ?? the-run(%r, $before) !! the-run(%r));
    }

    my @sections;
    for @runs.map(*<machine>).unique -> $m {
        my @mine = @runs.grep(*<machine> eq $m);
        my @suites = @mine.map(*<suite>).unique;
        my @parts;
        for @suites -> $s {
            my @history = @mine.grep(*<suite> eq $s).sort(*<stamp>);
            my %last = @history.tail;
            my $speed = %last<check> eq 'output';
            my $head = $speed
                ?? '<tr><th>engine</th><th class="num">right</th><th class="num">unchecked</th><th class="num">no answer</th><th class="num">speed</th><th class="num">by instructions</th><th class="num">from</th></tr>'
                !! '<tr><th>engine</th><th class="num">passed</th></tr>';
            my $rows = summary-rows(%last).map(-> @c {
                qq[<tr><td><span class="swatch" style="background:{colour(@c[0])}"></span>{esc(@c[0])}</td>]
                ~ ($speed ?? @c[1..6].map({ qq[<td class="num">{$_}</td>] }).join !! qq[<td class="num">{@c[1]}</td>]) ~ '</tr>'
            }).join;
            my $chart = '';
            if @history > 1 {
                # An older run counts with the programs that are still the same
                # today, so a suite that changes does not bend the line
                my &speed-of = -> %r, $e { speedup(%r, $e, 'instr', :programs(shared(%last, %r)))[0] };
                my @engines = %last<engines>.list;
                if $speed {
                    my @dates = @history.map(*<date>);
                    my @series = @engines.skip(1).map(-> $e {
                        %( name => $e, color => colour($e), values => @history.map({ speed-of($_, $e) }).list )
                    }).grep(*<values>.grep(*.defined));
                    # every line is against the reference, so a new one moves them all
                    my @marks = (1 ..^ @history).map(-> $i {
                        my ($a, $b) = @history[$i - 1], @history[$i];
                        my @what = ("another build of {@engines[0]}" if build-id($a, @engines[0]) ne build-id($b, @engines[0])),
                                   ("another system" if $a<system> ne $b<system>);
                        @what ?? %( i => $i, text => @what.join(', ') ) !! Empty
                    });
                    $chart = '<h3>Run by run</h3><p class="sub">Speed by instructions, Rakudo = 1, on the programs that have not changed since. A dashed line marks another build of Rakudo or another system.</p>'
                           ~ chart(@dates, @series, :@marks, :unit('×'));
                }
                $chart ~= all-runs(@history, @engines, &speed-of);
            }
            @parts.push: qq:to/END/;
            <h3><a href="{run-page(%last)}">{esc(%last<title>)}</a></h3>
            <p class="sub">{%last<date>}, {+%last<programs>} program{%last<programs> == 1 ?? '' !! 's'}, {@history.elems} run{@history == 1 ?? '' !! 's'} so far.</p>
            {notes(%last)}
            {%last<engines>.map(-> $e { my $b = build-line(%last, $e); $b ?? qq[<p class="sub">{esc($e)} built the programs first: $b. The time is the binary's.</p>] !! '' }).join}
            <div class="scroll"><table><thead>{$head}</thead><tbody>{$rows}</tbody></table></div>
            {$speed ?? '<h3>Program by program</h3>' ~ $STRIP-SAYS ~ strip(%last, &colour) ~ the-radial(%last) !! ''}
            $chart
            END
        }
        my %any = @mine.tail;
        @sections.push: qq[<h2>{esc($m)} <span class="thin">{esc(%any<system> // '')}</span></h2>\n] ~ @parts.join("\n");
    }

    my $body = qq:to/END/;
    <h1>Raku Bench</h1>
    <p class="tagline">The same programs on every Raku implementation. The answers are checked; then the times are compared.</p>
    <p class="sub"><b>Speed</b> is how many times faster than Rakudo, the reference, as a geometric mean over the programs both answered: Rakudo is 1×. <b>By instructions</b> is the same ratio for instructions retired, which a busy machine disturbs far less than seconds. Both rest only on programs that gave Rakudo's answer or one that cannot be checked (<b>unchecked</b>: Rakudo prints nothing, or something different each time); <b>from</b> says how many. A wrong answer, an error or a timeout is <b>no answer</b> and earns no time. Each suite stands by itself: there is no total score.</p>
    {@sections.join("\n") || '<p class="thin">no runs yet</p>'}
    <h2>About</h2>
    <p>Run by <a href="$repo">raku-bench</a>: Anton Antonov's <a href="https://github.com/antononcube/Raku-Application-Benchmarks">Raku Application Benchmarks</a> (here called fieldwork), the kernels of <a href="https://github.com/ash/rakupp">Raku++</a> and of <a href="https://github.com/tokuhirom/mutsu">mutsu</a>, <a href="https://github.com/Raku/roast">Roast</a> with no test excused, <a href="https://github.com/ash/RakuLaws">RakuLaws</a>, and the projects' own tests. The kernel suites are the home turf of the project that wrote them. See also <a href="https://eye.raku.online/">eye.raku.online</a>.</p>
    END
    $o.add('index.html').spurt(page('Raku Bench: every Raku, the same programs', $body));
    $o.add('CNAME').spurt("bench.raku.online\n");
    note "site: {+@runs} runs, {$o.add('index.html').s} bytes on the front page";
}
