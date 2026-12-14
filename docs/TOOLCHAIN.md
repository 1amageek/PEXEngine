# PEX Toolchain (Magic + Sky130)

The real PEX backend (`MagicPEXAdapter`, backendID `magic`) shells out to Magic
to extract parasitics from a layout. The integration tests are **gated**: they
call `MagicToolchain.locate()` and skip when Magic + the Sky130 PDK are absent,
so the suite stays green without them.

```
MagicPEXAdapterTests, MagicBackendEndToEndTests   ← skipped unless Magic + Sky130 present
validation/pex-backannotation.sh                  ← skips without Magic + ngspice + PDK
```

## Scripted setup / CI

`scripts/install-toolchain.sh` installs (or detects) Magic + Sky130 and exports
`MAGIC_BIN` / `PDK_ROOT`. `.github/workflows/realtool.yml` runs it on `macos-15`
(caching the built tools) and then `swift test`, so the gated real-tool tests run
on every push. The tests honor `MAGIC_BIN`/`PDK_ROOT`, so CI points them at the
installed tools.

## What you need

| Tool | Used for | Discovery (override) |
|---|---|---|
| Magic 8.3 | parasitic extraction (`ext2spice cthresh`) | `~/.local/magic/bin/magic` (`MAGIC_BIN`) |
| Sky130 PDK (volare) | extraction rules / cap tables | `~/.volare/volare/sky130/versions/<hash>` (`PDK_ROOT`) |
| ngspice | back-annotation reliability gate only | `PATH` |

## Build (macOS Apple Silicon, headless — no XQuartz)

```sh
brew install tcl-tk gnu-sed
export SDKROOT="$(xcrun --show-sdk-path)"     # else: "ld: library 'System' not found"
git clone https://github.com/RTimothyEdwards/magic ~/src/magic && cd ~/src/magic
CC="$(xcrun -f clang)" CXX="$(xcrun -f clang++)" \
  ./configure --prefix="$HOME/.local/magic" --without-x \
  --with-tcl=/opt/homebrew/opt/tcl-tk/lib --with-tk=/opt/homebrew/opt/tcl-tk/lib
sed -i 's#^SED *= .*#SED = /opt/homebrew/opt/gnu-sed/libexec/gnubin/sed#' defs.mak
make            # serial — not -j (Makefiles race on generated headers)
make install

pip3 install volare
volare enable --pdk sky130 <build-hash>
```

(See circuit-studio/docs/TOOLCHAIN.md for the full DRC/LVS toolchain including
Netgen.)

## Scope

Capacitance extraction is wired and validated (it matches the documented Sky130
met1 substrate cap, ~25.8 aF/µm² + 40.6 aF/µm fringe, and reproduces the correct
RC time constant in ngspice — see `validation/pex-backannotation.sh`).

Resistance extraction is wired for `extractMode = .rc` / `.rOnly`: the driver runs
`extresist threshold 0` after `select top cell` (the default threshold lumps away
small resistors, and without selecting the top cell `extresist all` targets the
empty `(UNNAMED)` cell). The parser groups the resulting resistor sub-nodes
(`Y`/`Y.n0`/`Y.t0` …) back into one net. `.cOnly` stays capacitance-only.

The default profile advertises a single extraction table. A request can
select multiple styles using distinct initialization decks for every corner.
See [the runtime requirements](../SPEC.md#14-config-schema-json). A selection
of RC tables does not establish transistor process qualification.

### Terminal resistance diagnostic

Run the separate metal1 check with an unused output directory. It requires
a compatible Sky130A installation, Magic, a POSIX shell, awk and timeout.
Set `PDK_ROOT` to the directory containing `sky130A` and `MAGIC_BIN` to the
absolute Magic executable path. The defaults use the local installations
under the home directory.

```sh
sh validation/magic-resistance.sh /path/to/new-results
```

The check selects one end of each conductor for extraction. Selecting both
names can emit the same physical branch twice. Inspect each style's
`terminal.res.ext`, `terminal.spice` and `magic.log` on failure.
Magic 8.3.652 at `d9e6c78` produced 12.5 ohms in the nominal raw network
and 12.5005 ohms in SPICE for the 100-square strip. The input conversion in
`extflat/EFread.c` adds half a milliohm before storing a floating-point
resistance. The diagnostic rejects that drift even if a whole-cell total
passes its tolerance. Keep the original values and verify the actual
exporter before using its SPICE resistances as a reference.

## Verify

```sh
echo 'quit -noprompt' | ~/.local/magic/bin/magic -dnull -noconsole   # "Magic 8.3 ..."
swift test --filter MagicBackendEndToEndTests                         # runs for real
sh validation/pex-backannotation.sh                                   # extract -> ngspice RC gate
```
