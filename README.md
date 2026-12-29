# PEXEngine

PEXEngine extracts, parses, validates, and persists exact corner-bound parasitic
evidence while keeping canonical database publication in a separate integration
package.

## Responsibility

| PEXEngine owns | PEXEngine does not own |
|---|---|
| Extraction requests, backend adapters, and run lifecycle | Workspace orchestration or approval policy |
| Canonical `ParasiticIR` semantics and SPEF/DSPF parsing | DesignDatabase schema adaptation |
| Corner binding, validation, summaries, and typed diagnostics | PDK discovery/process safety owned by support packages |
| Raw extraction artifacts, provenance, correlation, and evidence packets | Production trust issuance or release authorization |

`ParasiticDesignDatabaseIntegration` separately imports validated `ParasiticIR` into
an exact candidate revision. Xcircuite dispatches PEX through FlowRuntime.

## Public products

| Product group | Role |
|---|---|
| `PEXCore`, `PEXParsers` | Parasitic semantics and standard-format parsing |
| `PEXAdapters`, `PEXRuntime` | Native/external backend execution |
| `PEXPersistence` | Immutable extraction artifacts |
| `PEXEngine` | High-level composition |
| `PEXCLICore`, `pexengine` | Reusable and executable CLI surfaces |

## Start here

```bash
swift build
swift run pexengine --help
```

## Documentation

- [Detailed extraction and CLI reference](docs/reference.md)
- [Design](DESIGN.md)
- [Requirements](REQUIREMENTS.md)
- [Current work](REMAINING_TASKS.md)

### Routed DEF extraction inputs

For explicitly routed Native input, select `configurationKind: routedOpenRCXV1` in
the native reference and supply `--source-netlist-format verilog` to `pexengine
extract`. Configuration mode uses `inputs.sourceNetlistFormat: verilog`; the CLI
flag overrides that declaration. Omitting both retains SPICE compatibility. The
language is never inferred from a filename. Saved DEF and structural Verilog must
refer to the same actual candidate, including added physical instances. Routed
source selections explicitly cover each requested RC corner and bind original
rules plus full technology and cell LEF bytes. Reference loading alone does not
qualify extraction or bypass source, numerical, standard-output or STA gates.
