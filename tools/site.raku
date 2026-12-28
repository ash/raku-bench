# Builds bench.raku.online from results/: a static site, one front page, one
# page per run and one per suite with its history. No chart library and nothing
# fetched; a small script adds hover and a switchable legend to the charts,
# which read without it too.
#
#   raku tools/site.raku [--out=site-build] [--results=DIR]
#
# The look is that of eye.raku.online (ash/raku-eye); the charts are
# lib/Plots.rakumod's.

use lib $*PROGRAM.absolute.IO.parent.parent.add('lib').Str;
use Results;
use Plots;

my $here = $*PROGRAM.absolute.IO.parent.parent;
my $repo = 'https://github.com/ash/raku-bench';

sub esc(Str() $s) {
    $s.subst('&', '&amp;', :g).subst('<', '&lt;', :g).subst('>', '&gt;', :g).subst('"', '&quot;', :g)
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
    my @common = common([%r,]);
    %r<engines>.map(-> $e {
        my %v = %t{$e} // %();
        if %r<check> eq 'output' {
            my ($s, $w) = means(%r, $e, @common);
            my @on = $s.defined ?? @common !! %r<programs>.list;
            my ($i, $)  = speedup(%r, $e, 'instr', :programs(@on));
            my $nw      = speedup(%r, $e, 'wall', :programs(@on))[1];
            my $right = (%v<same> // 0) + (%v<close> // 0);
            my $open  = %v<unchecked> // 0;
            [ $e, $right, $open, $n - $right - $open, $s.defined ?? mean-of($s) !! '—', x2($w), x2($i), $nw ]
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

my $STRIP-SAYS = '<p class="sub">A mark for each program. The bar and the number are the mean.</p>';
my $RATIO-SAYS = '<p class="sub">How many times faster each program ran. Left of 1× is slower.</p>';

# Anton Antonov plots his benchmarks this way, so his suite gets one too
sub the-radial(%r --> Str) {
    return '' unless %r<suite> eq 'fieldwork';
    '<h3>All programs at once</h3><p class="sub">A spoke for each program: nearer the centre is faster.</p>'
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
    <p class="sub">Against <a href="../../{run-page(%old)}">{when-of(%old)}</a>{$left-out ?? ", without $left-out programs that are new, gone or edited" !! ''}.{$speed ?? ' Less is faster, and a change in the same build is noise. The last column has the programs that moved by more than 5% in instructions.' !! ''}</p>
    <div class="scroll"><table><thead><tr><th>engine</th><th>build</th>{$speed ?? '<th class="num">instructions</th><th class="num">seconds</th><th class="num">programs</th>' !! ''}<th>what moved</th></tr></thead><tbody>{$rows}</tbody></table></div>
    END
}

sub history-page(%r --> Str) { "history/{%r<machine>}/{%r<suite>}.html" }

my $BUSY-SAYS = 'Grey is a busy machine, which makes the seconds too long.';


# What a history's charts are drawn from
sub history-of(@history, @engines, &value --> Hash) {
    %( runs => @history, values => %( @engines.map(-> $e { $e => value($e).list }) ), marks => marks-of(@history) )
}

# The mean seconds of every engine in every run, and how many times faster than
# the reference in the same run that is
sub in-seconds(@history, @engines --> Hash) {
    my @on = common(@history);
    my $ref = @history.tail<engines>[0];
    my %h = history-of(@history, @engines, -> $e { @history.map({ mean-seconds($_, $e, @on) }) });
    %h<ratios> = against(%h<values>, @engines, $ref);
    %h<on> = +@on;
    %h
}

sub against(%values, @engines, Str $ref --> Hash) {
    %( @engines.grep(* ne $ref).map(-> $e {
        $e => (%values{$e}.list Z %values{$ref}.list).map(-> ($s, $r) { $s.defined && $r.defined ?? $r / $s !! Num }).list
    }) )
}

# Who has no line in it, and why
sub too-few(%r --> Str) {
    my @few = %r<engines>.grep({ !counted(%r).first($_) });
    @few ?? ' ' ~ @few.map({ "{esc($_)} answered only {answers-of(%r, $_)}" }).join(', ') ~ ', too few for a mean.' !! ''
}

# Where something other than the engines being compared changed: every "times
# Rakudo" moves with a new Rakudo, and everything with a new system
sub marks-of(@history --> Hash) {
    my $ref = @history.tail<engines>[0];
    my %m;
    for 1 ..^ @history -> $i {
        my ($a, $b) = @history[$i - 1], @history[$i];
        my @what = ("another build of $ref" if build-id($a, $ref) ne build-id($b, $ref)),
                   ("another system" if ($a<system> // '') ne ($b<system> // ''));
        %m{$i} = @what.join(', ') if @what;
    }
    %m
}

# An older run counts with the programs that are still the same today, so a
# suite that changes does not bend the line
sub speeds(@history, Str $e) {
    my %last = @history.tail;
    @history.map(-> %r { my $x = speedup(%r, $e, 'instr', :programs(shared(%last, %r)))[0]; $x.defined && $x > 0 ?? $x !! Num }).list
}

# The build a run measured, without the words that are the same every time
sub build-of(%r, Str $e --> Str) {
    my $about = %r<about>{$e} // return '—';
    my $v = $about.subst(/^ 'Welcome to Rakudo™ ' (<-[,\s]>+) .*/, { ~$0 }).subst(', checkout at ', ', ').subst(/^ ['Raku++' | 'mutsu'] ' '/, '')
                  .subst(/ \s '(' \d\d\d\d '-' .*/, '').subst(/ ', compiling' .*/, '').subst(/ \s* '[' <[0..9 a..f]>+ ']' $/, '')
                  .subst('no --version', '').subst(/ '.' $/, '');
    my $id = build-id(%r, $e);
    $v || ($id ?? "build $id" !! '—')
}

# What was timed before this site, for one program: only while it was the program
# it is today
sub parts-before(@earlier, %last, Str $p, @engines) {
    @earlier.grep({ .<cell>{$p}:exists }).grep({ !%last<source>{$p} || .<source>{$p} eq %last<source>{$p} }).map(-> %e {
        %( name => %e<name>, points => %e<points>, values => %e<cell>{$p}, ratios => against(%e<cell>{$p}, @engines.grep({ %e<cell>{$p}{$_}:exists }), @engines[0]) )
    }).list
}

# The same from the runs of this site
sub here(@history, Str $p, @engines, Bool $others --> Hash) {
    my %v = @engines.map(-> $e { $e => program-seconds(@history, $p, $e) });
    %( name => $others ?? 'this site' !! '', values => %v, ratios => against(%v, @engines, @engines[0]),
       points => @history.map(-> %r { %( date => %r<date>, build => build-of(%r, 'rakupp'), busy => busy(%r) ) }).list )
}

sub earlier-says(@earlier --> Str) {
    return '' unless @earlier;
    qq[<p class="sub">Dotted lines are changes of machine or method, not of an engine. The older timings are from our <a href="{esc(@earlier[0]<source>)}">dashboard</a>, where Rakudo was timed once per release.</p><ul class="sub">]
    ~ @earlier.map({ "<li><b>{esc(.<name>)}</b>: {esc(.<how>)}.</li>" }).join
    ~ '<li><b>this site</b>: the median of three runs, with about 0.004 s for starting each program.</li></ul>'
}

# The history of a suite on a machine: how each engine moved, as a whole and
# program by program, and every run with its page
sub the-history(@history, @earlier --> Str) {
    my %last = @history.tail;
    my @engines = %last<engines>.list;
    my $speed = %last<check> eq 'output';
    my %answers = history-of(@history, @engines, -> $e { @history.map(-> %r { (%r<about>{$e}:exists) ?? answers-of(%r, $e) !! Int }) });
    my $of = +%last<programs>;
    my @parts;
    if $speed {
        my %own = history-of(@history, @engines, -> $e { progress(@history, $e) });
        my @others = @engines.skip(1).list;
        my %against = history-of(@history, @others, -> $e { speeds(@history, $e) });
        my %seconds = in-seconds(@history, @engines);
        # the programs with the longest history first, and among them the ones
        # that moved most in any engine: by instructions, or a busy machine
        # would choose them
        my @programs = %last<programs>.map(-> $p {
            my @parts = |parts-before(@earlier, %last, $p, @engines), here(@history, $p, @engines, ?@earlier);
            %( title => short($p), :@parts, points => @parts.map({ +.<points> }).sum,
               moved => max(0, |@engines.map(-> $e { |program-progress(@history, $p, $e).grep(*.defined).map({ .log.abs }) })) )
        }).sort(-> %h { -%h<points>, -%h<moved>, %h<title> }).list;
        @parts.push: qq:to/PART/;
        <h2>Seconds</h2>
        <p class="sub">The mean over the %seconds<on> programs that every engine answered in every run.{too-few(%last)} {$BUSY-SAYS}</p>
        {timeline(%seconds, @engines, &colour, :unit(' s'), :label('Mean seconds of each engine in each run'))}
        <h2>Progress by instructions</h2>
        <p class="sub">Each engine against its own first run: up is faster. A busy machine hardly disturbs this.</p>
        {timeline(%own, @engines, &colour, :label('How many times faster each engine is than in its first run'))}
        <h2>Against Rakudo</h2>
        <p class="sub">How many times faster in the same run, by instructions.</p>
        {timeline(%against, @others, &colour, :label('How many times faster than Rakudo each engine was in each run'))}
        <h2>Programs answered</h2>
        {timeline(%answers, @engines, &colour, :unit(''), :$of, :label('How many programs each engine answered in each run'))}
        <h2>Program by program</h2>
        <p class="sub">Seconds, build by build. Point at one for its numbers.</p>
        {earlier-says(@earlier)}
        {stories(@programs, @engines, &colour, :label('Seconds each engine took for each program, build by build'))}
        PART
    }
    else {
        @parts.push: qq:to/PART/;
        <h2>Programs passed</h2>
        {timeline(%answers, @engines, &colour, :unit(''), :$of, :label('How many programs each engine passed in each run'))}
        PART
    }
    my $head = @engines.map({ qq[<th>{esc($_)}</th>] }).join;
    my %s = $speed ?? in-seconds(@history, @engines) !! %();
    my $rows = @history.kv.reverse.map(-> %r, $i {
        qq[<tr><td><a href="../../{run-page(%r)}">{when-of(%r)}</a>{$speed && busy(%r) ?? '<br><span class="thin">busy machine</span>' !! ''}</td>] ~ @engines.map(-> $e {
            my $v = !(%r<about>{$e}:exists) ?? '—' !! $speed ?? (%s<values>{$e}[$i].defined ?? mean-of(%s<values>{$e}[$i]) ~ ' s' !! '—') !! answers-of(%r, $e);
            my $x = $speed ?? (%s<ratios>{$e} // [])[$i] !! Num;
            qq[<td><b>{$v}</b>{$x.defined ?? ' ' ~ x2($x) !! ''}<br><span class="thin">{esc(build-of(%r, $e))}</span></td>]
        }).join ~ '</tr>'
    }).join;
    page("{%last<title>} — history", qq:to/END/, :base('../../'));
    <h1>{esc(%last<title>)}: the history</h1>
    <p class="sub">{+@history} runs on <b>{esc(%last<machine>)}</b> ({esc(%last<hardware> // '')}), from {@history[0]<date>} to {%last<date>}. <a href="../../{run-page(%last)}">The latest run</a>.</p>
    {@parts.join("\n")}
    <h2>Every run</h2>
    <p class="sub">{$speed ?? 'Mean seconds, times faster than Rakudo' !! 'Programs passed'}, and the build. Times are UTC.</p>
    <div class="scroll"><table class="runs"><thead><tr><th>run</th>{$head}</tr></thead><tbody>{$rows}</tbody></table></div>
    END
}

# The front page's summary: one panel per suite that has run more than once
sub progress-section(@histories, %earlier --> Str) {
    my @h = @histories.grep({ .elems > 1 && .[0]<check> eq 'output' });
    return '' unless @h;
    my @engines = @h.map({ |.tail<engines>.list }).unique.sort({ @order.first($_, :k) // 99, $_ }).list;
    my @panels = @h.map(-> @history {
        my %p = in-seconds(@history, @engines);
        %p<title> = @history.tail<title>.split(/ <[:(]> /)[0].trim;
        %p
    });
    my $links = @h.map(-> @history { qq[<a href="{history-page(@history.tail)}">{esc(@history.tail<title>.split(/ <[:(]> /)[0].trim)}</a>{(%earlier{@history.tail<suite>} // []) ?? " (since %earlier{@history.tail<suite>}[0]<points>[0]<date>)" !! ''}] }).join(', ');
    qq:to/END/;
    <h3>Progress</h3>
    <p class="sub">Mean seconds, run by run. $BUSY-SAYS Charts for every program: {$links}.</p>
    {panels(@panels, @engines, &colour, :columns(min(3, +@panels)), :label('Mean seconds of each engine in each run, per suite'))}
    END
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
            my $base = %r<cell>{$p}{@names[0]};
            "<tr><td>{esc($p.IO.basename.subst(/'.raku'$/, ''))}</td>" ~ @names.map(-> $e {
                my $c = %r<cell>{$p}{$e};
                !$c ?? '<td class="num dim">—</td>'
                    !! answered($c<verdict>)
                        ?? qq[<td class="num" title="{($c<instr> / 1e9).fmt('%.2f')} billion instructions, {($c<kib> / 1024).fmt('%.0f')} MB{$c<build> ?? ", built in {seconds($c<build-wall>)} s" !! ''}">{seconds($c<wall>)}{$c<verdict> eq 'unchecked' ?? ' ?' !! ''}{($c<build> // '') eq 'bundled' ?? ' b' !! ''}{$e ne @names[0] && $base && answered($base<verdict>) && $c<wall> > 0 ?? qq[ <span class="thin x">{x2($base<wall> / $c<wall>)}</span>] !! ''}</td>]
                        !! qq[<td class="num bad">{esc($c<verdict>)}</td>]
            }).join ~ '</tr>'
        }).join("\n");
        $programs = qq:to/END/;
        {the-radial(%r)}
        <h2>Seconds</h2>
        $STRIP-SAYS
        {strip(%r, &colour)}
        <h2>Seconds, program by program</h2>
        {dots(%r, &colour)}
        <h2>Against Rakudo</h2>
        $RATIO-SAYS
        {strip(%r, &colour, :ratio)}
        <h2>Each program</h2>
        <p class="sub">Median seconds, then times faster than Rakudo. Point at one for instructions and memory. <code>?</code>: the answer could not be checked.{%r<engines>.first({ builds(%r, $_) }) ?? ' <code>b</code>: not compiled, but bundled with the interpreter.' !! ''}{%r<overhead> ?? " Starting a program takes %r<overhead> s of each time." !! ''}</p>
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
        # timings from before this site, kept apart from its own runs
        my %earlier = @suites.map(-> $s {
            my $d = $here.add("earlier/$m/$s");
            $s => $d.d ?? $d.dir.grep(*.ends-with('.tsv')).sort.map({ read-earlier($_) }).Array !! []
        });
        my @parts;
        for @suites -> $s {
            my @history = @mine.grep(*<suite> eq $s).sort(*<stamp>);
            my %last = @history.tail;
            my $speed = %last<check> eq 'output';
            my $head = $speed
                ?? '<tr><th>engine</th><th class="num">right</th><th class="num">unchecked</th><th class="num">no answer</th><th class="num">seconds</th><th class="num">× Rakudo</th><th class="num">by instructions</th><th class="num">from</th></tr>'
                !! '<tr><th>engine</th><th class="num">passed</th></tr>';
            my $rows = summary-rows(%last).map(-> @c {
                qq[<tr><td><span class="swatch" style="background:{colour(@c[0])}"></span>{esc(@c[0])}</td>]
                ~ ($speed ?? @c[1..7].map({ qq[<td class="num">{$_}</td>] }).join !! qq[<td class="num">{@c[1]}</td>]) ~ '</tr>'
            }).join;
            my $chart = '';
            if @history > 1 {
                my @others = %last<engines>.skip(1).list;
                $chart = '<h3>' ~ ($speed ?? 'Against Rakudo, run by run' !! 'Run by run') ~ '</h3><p class="sub">'
                       ~ ($speed ?? 'How many times faster, by instructions.' !! 'Programs passed.') ~ '</p>'
                       ~ ($speed
                            ?? timeline(history-of(@history, @others, -> $e { speeds(@history, $e) }), @others, &colour, :label('How many times faster than Rakudo each engine was in each run'))
                            !! timeline(history-of(@history, %last<engines>, -> $e { @history.map(-> %r { (%r<about>{$e}:exists) ?? answers-of(%r, $e) !! Int }) }), %last<engines>, &colour, :unit(''), :of(+%last<programs>), :label('How many programs each engine passed in each run')));
                my $f = $o.add(history-page(%last));
                mkdir $f.parent;
                $f.spurt(the-history(@history, (%earlier{$s} // []).list));
            }
            @parts.push: qq:to/END/;
            <h3><a href="{run-page(%last)}">{esc(%last<title>)}</a></h3>
            <p class="sub">{%last<date>}, {+%last<programs>} program{%last<programs> == 1 ?? '' !! 's'}, {@history.elems} run{@history == 1 ?? '' !! 's'}.{@history > 1 ?? qq[ <a href="{history-page(%last)}">The history</a>.] !! ''}</p>
            <div class="scroll"><table><thead>{$head}</thead><tbody>{$rows}</tbody></table></div>
            {$speed ?? '<h3>Program by program</h3>' ~ strip(%last, &colour) ~ the-radial(%last) !! ''}
            $chart
            END
        }
        my %any = @mine.tail;
        @parts.unshift: progress-section(@suites.map(-> $s { @mine.grep(*<suite> eq $s).sort(*<stamp>).Array }), %earlier);
        @sections.push: qq[<h2>{esc($m)} <span class="thin">{esc(%any<system> // '')}</span></h2>\n] ~ @parts.join("\n");
    }

    my $body = qq:to/END/;
    <h1>Raku Bench</h1>
    <p class="tagline">The same programs on every Raku implementation, in seconds.</p>
    <p class="sub">A wrong answer gets no time. <a href="#reading">How to read the figures</a>.</p>
    {@sections.join("\n") || '<p class="thin">no runs yet</p>'}
    <h2 id="reading">How to read the figures</h2>
    <dl class="defs">
    <dt>seconds</dt><dd>The geometric mean for one program, over the programs that all engines answered. An engine that answered less than half has none.</dd>
    <dt>× Rakudo</dt><dd>How many times faster than Rakudo.</dd>
    <dt>by instructions</dt><dd>The same, counting instructions in place of seconds. A busy machine hardly changes them.</dd>
    <dt>from</dt><dd>How many programs the figures rest on.</dd>
    <dt>unchecked</dt><dd>Rakudo prints nothing, or something different each time. The time counts.</dd>
    <dt>no answer</dt><dd>A wrong answer, an error or a timeout. There is no time.</dd>
    <dt>charts</dt><dd>The scales are logarithmic. A wide bar is the mean, and a dashed upright line is a new Rakudo or a new system.</dd>
    </dl>
    <h2>About</h2>
    <p>The programs are Anton Antonov's <a href="https://github.com/antononcube/Raku-Application-Benchmarks">Raku Application Benchmarks</a>, here called fieldwork, and the kernels of <a href="https://github.com/ash/rakupp">Raku++</a> and <a href="https://github.com/tokuhirom/mutsu">mutsu</a>, each the home turf of its own project. See also <a href="https://eye.raku.online/">eye.raku.online</a>.</p>
    END
    $o.add('index.html').spurt(page('Raku Bench: every Raku, the same programs', $body));
    $o.add('CNAME').spurt("bench.raku.online\n");
    note "site: {+@runs} runs, {$o.add('index.html').s} bytes on the front page";
}
