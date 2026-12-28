## Passive wire records for Sophia's WM v1 protocol. Every offset, size, and
## bound here is a fixed contract with Sophia's corpus; the encoders, decoders,
## and validation that enforce it live in `src/sophia/wm_v1.nim`.

const
  ## Fixed octet run shared by indicator labels and layout names. Declared
  ## ahead of the type section because it bounds an array field.
  indicatorLabelLen* = 32
  profileDigestLen* = 32

type
  ProfileIdentity* = object
    connectionEpoch*: uint64
    profileGeneration*: uint64
    profileDigest*: array[profileDigestLen, byte]

  ProfileOutcomeKind* {.pure.} = enum
    accepted = 1
    rejectedIdentity = 2
    rejectedState = 3

  ProfileCommand* = object
    transaction*: uint64
    identity*: ProfileIdentity

  ProfileCompletion* = object
    transaction*: uint64
    identity*: ProfileIdentity
    outcome*: ProfileOutcomeKind

  OutputHandle* = tuple[output, generation: uint64]
    ## A Sophia output identity: the opaque id paired with the generation it
    ## was seen at. A reused id with a new generation is a different output.

  SnapshotOutput* = object
    policyKey*: uint64
    output*: uint64
    generation*: uint64
    focusIndex*: uint32
    focusGeneration*: uint32
    x*: int32
    y*: int32
    width*: int32
    height*: int32
    workX*: int32
    workY*: int32
    workWidth*: int32
    workHeight*: int32

  SnapshotSurface* = object
    surfaceIndex*: uint32
    surfaceGeneration*: uint32
    stateGeneration*: uint64
    currentOutput*: uint64
    capabilityBits*: uint16
    kind*: uint16
    requestStateBits*: uint16
    currentStateBits*: uint16
    transientIndex*: uint32
    transientGeneration*: uint32
    x*: int32
    y*: int32
    width*: int32
    height*: int32
    minWidth*: int32
    minHeight*: int32
    maxWidth*: int32
    maxHeight*: int32
    exactWidth*: int32
    exactHeight*: int32

  SnapshotAction* = object
    action*: uint64
    sessionOperationSlot*: uint16
    name*: string

  SnapshotSessionOperation* = object
    operation*: uint64
    slot*: uint16
    targetBits*: uint16

  LaunchOriginRecord* = object
    ## One opaque launch context, in either direction. Outbound it names a
    ## window whose place a launch could inherit; inbound it names the first
    ## surface of a child and the context frozen when that child connected.
    ## Index zero is a valid surface, so presence is carried by the generation.
    surfaceIndex*: uint32
    surfaceGeneration*: uint32
    epoch*: uint64
    token*: uint64

  OutputLaunchContext* = object
    output*, generation*, epoch*, token*: uint64

  SnapshotSurfaceClassification* = object
    surfaceIndex*: uint32
    surfaceGeneration*: uint32
    classification*: uint64

  ProjectionOutput* = object
    output*: uint64
    placementCount*: uint32
    focusIndex*: uint32
    focusGeneration*: uint32

  ## Policy-authored desktop status. The label is a fixed octet run so the
  ## record stays fixed width; `labelLen` gives the used prefix and the rest
  ## must be zero.
  ProjectionIndicator* = object
    output*: uint64
    slot*: uint32
    indicator*: uint64
    action*: uint64
    stateBits*: uint16
    labelLen*: uint16
    label*: array[indicatorLabelLen, byte]

  ProjectionOutputStatus* = object
    output*: uint64
    focusBits*: uint16
    layoutLen*: uint16
    layout*: array[indicatorLabelLen, byte]

  ProjectionPlacement* = object
    surfaceIndex*: uint32
    surfaceGeneration*: uint32
    stateGeneration*: uint64
    x*: int32
    y*: int32
    width*: int32
    height*: int32
    requestedWidth*: int32
    requestedHeight*: int32
    cropX*: int32
    cropY*: int32
    cropWidth*: int32
    cropHeight*: int32
    transform*: uint16
    presentationBits*: uint16

const
  ## Negotiated capability bits, one owner for every Hagia codec and client.
  ## Values are the wire's; the bits declared further below are the same
  ## family, kept beside the records they gate.
  capabilityBindings* = 1'u64 shl 0
  capabilityActions* = 1'u64 shl 1
  capabilityMultiOutput* = 1'u64 shl 2
  capabilityPointerInteractions* = 1'u64 shl 3
  capabilityChrome* = 1'u64 shl 4
  capabilityPolicyDirty* = 1'u64 shl 5
  capabilityConfiguration* = 1'u64 shl 6
  capabilitySessionOperations* = 1'u64 shl 7
  capabilityIndicators* = 1'u64 shl 8
  capabilityProfileActivation* = 1'u64 shl 9
  capabilityLaunchPlacement* = 1'u64 shl 10
  capabilityTabGroups* = 1'u64 shl 11
  capabilityTranslationGroups* = 1'u64 shl 12

  ## Optional capability: launch origin. Hagia publishes an opaque context
  ## token for each live managed window it could place a launch against, and
  ## Sophia echoes the one it froze when a child connected. Negotiated whenever
  ## both sides support it; there is no profile setting, because a token that
  ## is never echoed costs nothing and the placement it enables is what an
  ## operator already expects.
  capabilityLaunchOrigin* = 1'u64 shl 14
  capabilityOutputLaunchContext* = 1'u64 shl 17
  capabilitySurfaceInstances* = 1'u64 shl 18
  capabilityPresentationActions* = 1'u64 shl 19
  ## Optional capability: Sophia reports Held and Ended for the chords behind
  ## the actions a Configuration declares, in `configurationActionLifecycleKind`
  ## rows. Without it the recent-windows switcher falls back to a modal one.
  capabilityActionLifecycle* = 1'u64 shl 20
  ## Optional capability: a followed chord's keyboard activations arrive as
  ## ChordAction, naming the activation and its chord, so the switcher can tell
  ## them from the same action invoked another way.
  capabilityChordActions* = 1'u64 shl 21
  ## Optional capability: an Overlay presentation may take non-modifier keys
  ## while a chord is held, so the held switcher answers Escape, Enter and
  ## the arrows as niri's does. Modifiers keep their ordinary routing.
  capabilityHeldCapture* = 1'u64 shl 22
  configurationActionLifecycleKind* = 65294'u16
  capabilityOutputActions* = 1'u64 shl 15
  capabilityOutputPolicyKeys* = 1'u64 shl 16
  snapshotOutputPolicyKeyRecordKind* = 65287'u16

  ## Optional capability: Sophia may send `pointerFocus` projection causes.
  ## Requested only when the profile turns focus-follows-mouse on, so a server
  ## that selects it is telling the codec those causes are expected.
  capabilityPointerFocus* = 1'u64 shl 13

  ## Snapshot record discriminator and the capability bit the codec reads to
  ## decide whether a surface may take focus.
  snapshotSurfaceClassificationRecordKind* = 0xFF00'u16
  projectionLaunchContextRecordKind* = 0xFF05'u16
  snapshotLaunchOriginRecordKind* = 0xFF06'u16
  projectionOutputLaunchContextRecordKind* = 0xFF08'u16
  outputLaunchContextSize* = 32
  surfaceFocusable* = 1'u16 shl 2
  snapshotSurfaceCapabilityMask* = 0x1f'u16
  snapshotSessionOperationTargetMask* = 1'u16
  projectionTabGroupRecordKind* = 0xff01'u16
  projectionTabMemberRecordKind* = 0xff02'u16
  projectionTranslationGroupRecordKind* = 0xff03'u16
  projectionTranslationMemberRecordKind* = 0xff04'u16
  projectionTabGroupSize* = 48
  projectionTabMemberSize* = 24
  projectionTranslationGroupSize* = 32
  projectionTranslationMemberSize* = 24
  maxTabGroups* = 1024
  maxTabMembers* = 2048

  maxOutputs* = 16
  maxSurfaces* = 1024
  maxBindings* = 256
  maxActionNameBytes* = 128
  snapshotOutputSize* = 56
  snapshotSurfaceSize* = 80
  snapshotActionSize* = 140
  snapshotSurfaceClassificationSize* = 16
  launchOriginRecordSize* = 24
  maxLaunchOriginRecords* = 1024
  snapshotSessionOperationSize* = 12
  projectionOutputSize* = 24
  projectionPlacementSize* = 60
  projectionIndicatorSize* = 64
  projectionOutputStatusSize* = 48
  maxIndicators* = 256
  maxIndicatorsPerOutput* = 32
