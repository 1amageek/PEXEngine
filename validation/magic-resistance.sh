#!/bin/sh
# Compare two independent metal1 paths before and after Magic SPICE export.
set -eu
export LC_ALL=C
unset CDPATH
magic=${MAGIC_BIN:-"$HOME/.local/magic/bin/magic"}
PDK_ROOT=${PDK_ROOT:-"$HOME/.volare"}
export PDK_ROOT
rc="$PDK_ROOT/sky130A/libs.tech/magic/sky130A.magicrc"
if [ "$#" -ne 1 ] || [ ! -x "$magic" ] || [ ! -f "$rc" ]; then
    echo "Usage: MAGIC_BIN=/path/to/magic PDK_ROOT=/path/to/pdk sh $0 NEW_DIRECTORY" >&2
    exit 2
fi
for path in "$magic" "$PDK_ROOT"; do
    case "$path" in
        /*) ;;
        *) echo "Use absolute tool and PDK paths" >&2; exit 2 ;;
    esac
done
mkdir -- "$1"
cd -- "$1"
timeout 10 "$magic" --version > version.txt
timeout 10 "$magic" --commit > commit.txt
cat > extract.tcl <<'TCL'
extract style $env(PEX_STYLE)
load terminal
foreach {name length y0 y1 index} {long 100 0 1 1 short 20 3 8 3} {
    box values 0um ${y0}um ${length}um ${y1}um
    paint metal1
    box values 0um ${y0}um 0um ${y1}um
    label $name west metal1
    port make $index west
    box values ${length}um ${y0}um ${length}um ${y1}um
    label ${name}_far east metal1
    port make [expr {$index + 1}] east
}
save terminal
extract do local
extract all
select top cell
extresist threshold 0
extresist tolerance 1
extresist extout on
# One request per conductor. Both ends are still required in the network.
extresist include long
extresist include short
extresist all
ext2spice cthresh 0
ext2spice rthresh 0
ext2spice extresist on
ext2spice subcircuit top on
ext2spice -o terminal.spice
puts TERMINAL_EXPORT_DONE
quit -noprompt
TCL

failed=0
for corner in nom hrhc hrlc lrhc lrlc; do
    case "$corner" in
        nom) sheet=125; style='' ;;
        hr*) sheet=145; style=$corner ;;
        lr*) sheet=105; style=$corner ;;
    esac
    export PEX_STYLE="ngspice($style)"
    mkdir "$corner"
    (cd "$corner" && timeout 30 "$magic" -dnull -noconsole -rcfile "$rc" ../extract.tcl) > "$corner/magic.log" 2>&1
    if ! grep -Fxq TERMINAL_EXPORT_DONE "$corner/magic.log" ||
       ! grep -Fxq "style $PEX_STYLE" "$corner/terminal.ext" ||
       ! grep -Fxq 'tech sky130A' "$corner/terminal.ext"; then
        echo "$corner: missing completion or wrong extraction style/technology" >&2
        exit 1
    fi
    awk -v corner="$corner" -v sheet="$sheet" '
        function abs(x) { return x < 0 ? -x : x }
        function fail(reason) { print corner, reason, $0; invalid=1 }
        function edge(source, a, b, r,    key) {
            if (b == "long" || b == "short") { key=a; a=b; b=key }
            if (!(a in squares) || b != a "_far") { fail("unexpected endpoints"); return }
            if (r !~ /^[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$/ || !(r+0 > 0)) {
                fail("invalid resistance"); return
            }
            if (++count[source,a] != 1) fail("duplicate branch")
            value[source,a]=r+0
        }
        BEGIN { squares["long"]=100; squares["short"]=4 }
        FILENAME==ARGV[1] {
            if ($1=="scale") {
                if (++scales!=1 || NF!=4 || $2!=1000 || $3!=1 || $4!=500000) fail("invalid scale")
            } else if ($1=="resist" && NF==4 && $2 ~ /^"[a-z_]+"$/ && $3 ~ /^"[a-z_]+"$/) {
                gsub(/"/,"",$2); gsub(/"/,"",$3)
                edge("raw",$2,$3,$4)
            } else if ($1!="rnode") fail("unexpected resistance record")
            next
        }
        $1==".subckt" {
            if (++headers!=1 || NF!=6 || $2!="terminal" || $3!="long" || $4!="long_far" ||
                $5!="short" || $6!="short_far") fail("unexpected ports")
        }
        /^[[:space:]]*[Rr]/ {
            if (NF!=4) fail("invalid SPICE resistor")
            else edge("spice",$2,$3,$4)
        }
        END {
            if (scales!=1 || headers!=1) fail("missing scale or port list")
            for (name in squares) {
                expected=squares[name]*sheet/1000
                raw=value["raw",name]; spice=value["spice",name]
                ok=(!invalid && count["raw",name]==1 && count["spice",name]==1 &&
                    abs(raw-expected)<1e-12 && abs(spice-expected)<1e-12 && abs(raw-spice)<1e-12)
                printf "%s %s expected=%.12g raw=%.12g spice=%.12g ohm %s\n", corner,name,expected,raw,spice,(ok?"PASS":"FAIL")
                if (!ok) numericFailure=1
            }
            exit (invalid || numericFailure)
        }
    ' "$corner/terminal.res.ext" "$corner/terminal.spice" || failed=1
done
exit "$failed"
