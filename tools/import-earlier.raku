# Copies our own timings from before this site into earlier/: the kernels of
# Raku++ from the dashboard of raku.online. It measures nothing, and the files
# it writes say how the numbers were made and on which machine. Only our own
# measurements belong there, not those that other projects publish.
#
#   raku tools/import-earlier.raku RAKU.ONLINE RAKUPP
#
# The arguments are checkouts. A program that has changed since a timing is left
# out of it. lib/Results.rakumod reads the files (read-earlier).

use JSON::Fast;

my $here = $*PROGRAM.absolute.IO.parent.parent;

sub git(IO() $repo, *@args --> Str) {
    my $p = run('git', '-C', ~$repo, |@args, :out, :err);
    $p.err.slurp(:close);
    $p.out.slurp(:close).trim
}

#| The hash bench.raku writes for a program
sub hash-of(IO() $repo, Str $path --> Str) {
    my $p = run('shasum', '-a', '256', ~$repo.add($path), :out);
    $p.out.slurp(:close).substr(0, 12)
}

sub write-file(Str $suite, Str $file, %head, %hash, @rows) {
    my $f = $here.add("earlier/mac-m4/$suite/$file.tsv");
    mkdir $f.parent;
    $f.spurt: (
        '# format=1',
        |<name source from how held>.grep({ %head{$_} }).map({ "# $_=%head{$_}" }),
        |%hash.sort.map({ "# program {.key}={.value}" }),
        <date build program engine seconds>.join("\t"),
        |@rows.map(*.join("\t")),
    ).join("\n") ~ "\n";
    note "{$f.relative($here)}: {+@rows} timings";
}

# The kernels of Raku++ as the dashboard of raku.online has them: one point per
# release and per sitting. Its Rakudo was timed once per Rakudo release and is
# repeated at every point; only the points where it changes are kept here.
sub MAIN(IO() $site, IO() $rakupp) {
    my $json = 'sites/spec/src/data/dashboard.json';
    my @points = from-json($site.add($json).slurp)<releases>.list;
    my $commit = git($site, 'log', '-1', '--format=%h', '--', $json);
    for (bench => [ '1-apple-m3', 'Apple M3', 'another Mac', '' ], bench_m4 => [ '2-apple-m4', 'Apple M4', 'the Mac of this page',
        ' The last two builds are profile-guided, as releases are since v5.13.0; the ones this site times are not, and are slower.' ]) -> $b {
        my ($file, $name, $mac, $more) = |$b.value;
        my (@rows, %hash, %last);
        for @points.grep({ .{$b.key} }) -> %p {
            my $build = %p<tag>.starts-with('v') ?? %p<tag> !! "main{%p<commit> ?? " %p<commit>" !! ''}";
            for %p{$b.key}.sort(*.key) -> (:key($kernel), :value(%t)) {
                my $path = "tools/bench/$kernel.raku";
                # one commit only: the program is what it was at every point
                %hash{$path} //= git($rakupp, 'log', '--format=%h', '--', $path).lines == 1 ?? hash-of($rakupp, $path) !! '';
                next unless %hash{$path};
                # Rakudo as it ships: RakuAST is its default since 2026.09
                my $rakudo = %p<date> ge '2026-09-28' ?? (%t<rakuast> // %t<rakudo>) !! %t<rakudo>;
                for (rakudo => $rakudo, rakupp => %t<interp>, rakupp-exe => %t<native>, mutsu => %t<mutsu>) -> (:key($e), :value($ms)) {
                    next without $ms;
                    next if $e eq 'rakudo' && %last{$kernel}.defined && %last{$kernel} == $ms;
                    %last{$kernel} = $ms if $e eq 'rakudo';
                    @rows.push: [ %p<date>, $build, $path, $e, ($ms / 1000).fmt('%.4f') ];
                }
            }
        }
        write-file 'rakupp-kernels', $file, %(
            :$name, source => 'https://raku.online/spec/dashboard/', from => "$json of ash/raku.online at $commit", held => 'rakudo',
            how => "$mac, the fastest of six runs of every release of Raku++ and of main in between. Rakudo was timed once for each of its releases, and its line is level in between.$more",
        ), %(%hash.grep(*.value)), @rows;
    }
}
