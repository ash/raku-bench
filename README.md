# raku-bench

Runs the same programs on every Raku implementation of a machine, checks what
they answer, and records how long they took.

## Running

```sh
cp engines.example.conf engines.conf      # then put in your paths and machine name
raku bench.raku fieldwork --rounds=3    # one suite, on every engine
raku report.raku                          # the newest results, as Markdown
```

Any Raku can run the two scripts. They also need `git`, `tar` and
`/usr/bin/time`, so for now they work on macOS and are meant to work on Linux,
but not on Windows.

| Option | |
|---|---|
| `--rounds=N` | time every program N times (default 1) |
| `--only=TEXT` | only programs with TEXT in their path |
| `--first=N` | only the first N programs |
| `--engines=a,b` | only these engines |

## Engines that compile

An engine can build each program before it runs it. Raku++'s `--exe`, which
turns a program into C++ and then into a native binary, is one:

```
rakupp-exe  compile $HOME/rakupp/build/rakupp --exe {file} -o {out}
```

`{file}` is the program and `{out}` the binary. The build is timed by itself
and gets a line of its own in the results, round 0, whose verdict says what
came out: `native`, `bundled` (Raku++ embedded its interpreter, because it
cannot compile that program yet; the report marks its time `b`) or
`uncompiled`. The binary is started once untimed, because a new file's first
start is slower than any after it, and then timed like every other engine.

## The suites

Nothing is copied into this repository. A file in `suites/` says where a
project's checkout is and which programs to take from it. The path is `root`,
or the environment variable that `env` names.

| Suite | From | Checked by |
|---|---|---|
| `fieldwork` | Anton Antonov's [Raku Application Benchmarks](https://github.com/antononcube/Raku-Application-Benchmarks) | output |
| `rakupp-kernels` | [Raku++](https://github.com/ash/rakupp) `tools/bench` | output |
| `mutsu-kernels` | [mutsu](https://github.com/tokuhirom/mutsu) `benchmarks` | output |
| `roast` | [Roast](https://github.com/Raku/roast) | TAP |
| `rakulaws` | [RakuLaws](https://github.com/ash/RakuLaws) | TAP |
| `rakupp-tests` | Raku++ `t/regression` | the program itself |
| `mutsu-tests` | mutsu `t` | TAP |

`fieldwork` needs its modules installed for every engine.

## What makes it fair

- **A time counts only with a right answer.** A program that fails, crashes or
  prints something else has that in its cell, not a number.
- **One program at a time**, and the engine that goes first keeps changing.
- **No test is excused.** Roast marks tests that Rakudo is allowed to fail.
  Some engines obey the marks and some don't, so they are blanked, in a
  temporary copy of the checkout. The figures are therefore lower than the
  ones the projects publish.
- **Home turf is labelled.** A project's own tests favour that project. They
  count only where the reference engine passes them too.
- **No total score.** Each suite is reported by itself.

## Verdicts

| | |
|---|---|
| `same`, `close` | the reference's output, or the same but for numbers less than a millionth apart |
| `pass`, `partial 5/6` | all tests passed, or how many of the planned ones |
| `differs`, `failed` | another output, or an error |
| `crashed`, `timeout` | killed by a signal, or by the suite's `limit` in seconds |
| `unchecked` | the reference prints nothing, fails, or answers differently each time |
| `excluded` | a project's own test that the reference does not pass |
| `uncompiled` | an engine that compiles could not build the program |

The reference is the first engine in `engines.conf`.

## Results

The results are kept in this repository, so the history is in git, and they
are published at [bench.raku.online](https://bench.raku.online/): a push that
changes `results/` rebuilds the site (`tools/site.raku`, run by the released
Raku++ in `.github/workflows/site.yml`). To see it before pushing:

```sh
raku tools/site.raku --out=site-build     # then open site-build/index.html
```

Everything is drawn in seconds first, Rakudo's too, with how many times faster
than Rakudo as the second measure. Times Rakudo alone would hide a faster
Rakudo, and an engine that keeps pace with it would seem to stand still.

Each run is drawn (`lib/Plots.rakumod`): the seconds of each program, one row
per engine and then one row per program; how many times faster than Rakudo each
program ran; and for fieldwork the radial chart Anton Antonov draws.

An engine's mean seconds are a geometric mean over the programs that all the
engines answered (`common` in `lib/Results.rakumod`). An engine that answered
less than half of a suite is not counted there and has no mean: it would leave
too few programs to compare the others on. So a mean, and its times Rakudo, can
rest on fewer programs than the figures of `report.raku`, which compares each
engine with Rakudo alone.

### Keeping the history

Every full run is kept for good, one file each, and nothing is averaged away:
later questions can go back to the single timings.

- Commit every full run, and never edit or delete one. If something about a run
  is worth knowing, add a line `# note=…` near the top; the report and the site
  print it.
- `bench.raku` never writes over a file. A run with `--only`, `--first` or
  `--engines` says `# partial=…`, and one that was cut short has no
  `# finished=…`; the site leaves both out.
- A suite's programs change. Each file has the hash of every program, and runs
  are compared on the programs that are the same in both.
- `# format=` is the version of the file format. `lib/Results.rakumod` must go
  on reading every older one: the site is built from all the files, and stops at
  one it cannot read.

To see what changed between two runs, on one machine or two:

```sh
raku report.raku results/mac-m4/NEW.tsv --since=previous
raku report.raku results/mac-m4/NEW.tsv --since=results/mac-m4/OLD.tsv
```

Compare the instructions first. With the same builds, two runs a few hours
apart on a busy machine differed by at most 0.3% in instructions over a kernel
suite, and by up to 27% in seconds. Fieldwork differed by up to 2%, and some of
its programs by far more, because they work on random data. So an engine whose
build is the same is the measure of how much of a change to believe.
The site has the same comparison on each run's page.

### Progress on the site

A suite that has run more than once has a page with its history,
`history/MACHINE/SUITE.html`, and the front page sums them up. All of it is
drawn anew from every file in `results/`, so there is nothing else to keep:

- **Seconds**: the mean seconds of every engine in every run, on the programs
  that are the same in all the runs. Runs made on a busy machine (a median load
  above half its cores) are on grey, and the lines that touch them are pale:
  other work made their seconds too long.
- **Progress by instructions**: each engine against its own first run. Every
  run is compared with the one before it, on the programs that are the same in
  both, and the steps are multiplied (`progress` in `lib/Results.rakumod`).
  Other engines do not move the line, and neither do programs that are added or
  edited.
- **Against Rakudo**: the times-faster figure of every run. A dashed line marks
  another build of Rakudo or another system, which moves all of them.
- **Programs answered**, or passed.
- **Program by program**: the seconds of each, build by build, with the timings
  from before this site where there are any (see below).

- **Every run**, with the builds it measured.

The x axis is time, so two runs of one evening sit side by side; program by
program the builds are evenly spaced.

### Timings from before this site

`earlier/MACHINE/SUITE/` has our own timings of the same programs from before
this site: the kernels of Raku++ since July 2026, which the [dashboard of
raku.online](https://raku.online/spec/dashboard/) shows too.
`tools/import-earlier.raku` copies them from a checkout of that repository, and
leaves out a program that has changed since. Each file says how its numbers were
made. The site publishes only what we measured ourselves, so timings from other
projects do not go there.

They are drawn only program by program, each source as a stretch of its own
that no line leaves: another machine, or the fastest run in place of the median,
makes a step that is not a change of an engine. No mean and no table uses them.

Each run writes a new file in `results/MACHINE/`, where MACHINE is the name in
`engines.conf`, such as `mac-m4` or `linux-ryzen7`. The file has the machine's hardware and
system, this repository's commit, the suite's commit, and the engines with
their versions, a hash of each binary and the commit its checkout was at (which
can be later than what the binary was built from), then a line for every single run with
its verdict, wall and CPU seconds, peak memory, instructions retired and the
machine's load. On a busy machine the instructions are steadier than the
seconds. Linux's `time` does not report them, so they are 0 there.

The seconds include about a hundredth for starting and timing the program. The
file records how much it was, as `overhead`.
