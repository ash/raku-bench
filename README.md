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

Each run is drawn (`lib/Plots.rakumod`): how many times faster than Rakudo each
program ran, one row per engine; the seconds, one row per program; and for
fieldwork the radial chart Anton Antonov draws. A suite with two runs or more
also gets its history.
 Commit full
runs, not trials. A line `# note=…` near the top of a file says something
worth knowing about the run, and the report prints it.

Each run writes a new file in `results/MACHINE/`, where MACHINE is the name in
`engines.conf`, such as `mac-m4` or `linux-ryzen7`. The file has the engines with their versions and a
hash of each binary, the suite's commit, then a line for every single run with
its verdict, wall and CPU seconds, peak memory, instructions retired and the
machine's load. On a busy machine the instructions are steadier than the
seconds. Linux's `time` does not report them, so they are 0 there.

The seconds include about a hundredth for starting and timing the program. The
file records how much it was, as `overhead`.
