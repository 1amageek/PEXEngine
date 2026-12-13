# PEXAdapters

## Purpose and Scope
Host backend implementations of PEXExtracting. Parent: [PEXEngine](../../DESIGN.md). Children: [NativeBackend](NativeBackend/DESIGN.md) and [ProcessExecution](ProcessExecution/DESIGN.md). Existing Magic/OpenRCX are platform process adapters.

## Responsibilities and Boundaries
Owns concrete backend execution and observed identity. Core owns contracts; Runtime owns orchestration; Persistence owns retained artifact identity. Backends provide observations, not process trust.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [PEXEngine](../../DESIGN.md) | parent | Extraction ownership | Backend module | Default registration is explicit |
| [NativeBackend](NativeBackend/DESIGN.md) | child | Actual native execution | Local CPU backend | Qualification remains independent |
| [PEXCore](../PEXCore/DESIGN.md) | depends on | PEXExtracting | Typed output and failure | No invented raw file for canonical output |
| [PEXRuntime](../PEXRuntime/DESIGN.md) | used by | Adapter invocation | Captured request lifecycle | Results retain truthful provenance |

## Architecture
```mermaid
flowchart LR
  Runtime --> PEXExtracting
  PEXExtracting --> NativeBackend
  PEXExtracting --> External[Magic / OpenRCX process adapters]
  NativeBackend --> PEXNative
  External --> SignoffToolSupport
```

## Contracts and Invariants
Magic requests the top subcircuit from ext2spice for both capacitance and RC
extraction. The raw deck retains the extractor's port inventory. The source
netlist supplies no labels to this step. The corner, thresholds, process owner
and captured output lifetime are unchanged.

Successful adapters publish admitted actual outputs with measured implementation identity. Failed operations retain observed identity and complete generated evidence. No mock/CPU/external fallback is silently selected. PEXDefaultBackends registers native, Magic and OpenRCX; requests select one backend explicitly. Native default policy is admitted by its nonthrowing constructor, configurable policy remains throwing.

## Verification and Change Impact
NativeMagicGroundCapacitanceCorrelationTests uses one supplemental terminal on
the min-X face of each independent conductor, in the captured layout grid.
The matching source declares those ports. Both engines read identical GDS
geometry. Magic sees no drawn ports on these rectangles, so comparison covers
only the capacitive observables. The native source gate stays mandatory.

PEXAdaptersTests owns backend behavior; PEXRuntimeTests owns public run composition and evidence retention. Shared-state changes are checked at their owner. Default registration and external process qualification remain separate verification boundaries.

`MagicPEXAdapterTests.runsDistinctInstalledProfileDecks` uses the locator-normalized provider root for installed Sky130 A/B decks, verifies actual deck selection, and attaches invocation identity plus raw logs and output. A/B are distinct physical profiles; this evidence does not establish tt/ss corners or process qualification.
