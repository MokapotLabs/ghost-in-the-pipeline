module dev.ghost
app "Ghost in the Pipeline" via local

connector model = decision.query.jev@1 (
  model = "tev1:0.8b",
  baseUrl = "http://localhost:11434",
  connection = local-ollama
)
connector model4b = decision.query.jev@1 (
  model = "tev1:latest",
  baseUrl = "http://localhost:11434",
  connection = local-ollama
)
connector ai-player-model-jev = decision.query.jev@1 (
  model = "~typesafe/jev-latest",
  baseUrl = "https://openrouter.ai/api/v1",
  connection = openrouter-primary
)
connector game = ghost.session@1

java dev.ghost
  record Maze
    size: int32
    walls: list<int32>
    exitRoom: int32
    exitDirection: int32

  record RoomMemory
    room: int32
    visits: int32
    edges: string

  record GameState
    seed: int64
    level: int32
    lastLevel: int32
    maze: Maze
    room: int32
    direction: int32
    remaining: list<int32>
    memory: list<RoomMemory>
    status: string
    moves: int32
    actions: int32
    collisions: int32
    repeats: int32
    explored: int32
    exitsFound: int32
    lastAction: string
    message: string

  record ActionLog
    turn: int32
    level: int32
    room: int32
    direction: int32
    action: string
    result: string
    latencyMs: int64
    player: string
    signal: string
    signalTrend: string

  record SignalReading
    room: int32
    signal: string

  record NavigationSignal
    signal: string
    signalTrend: string
    level: int32
    room: int32
    readings: list<SignalReading>

  record RunState
    game: GameState
    generation: string
    segment: string
    revision: int64
    player: string
    action: string
    decisions: int32
    maxDecisions: int32
    deadline: int64
    observedAt: int64
    decisionStarted: int64
    stopReason: string
    stack: list<int32>
    log: list<ActionLog>
    navigation: NavigationSignal
    agentClues: bool

  record ModelTurn
    run: RunState
    request: <tpf.decision.DecisionRequest>

  record Chosen
    run: RunState
    result: <tpf.decision.DecisionResult>

  record LargeModelTurn
    run: RunState
    request: <tpf.decision.DecisionRequest>

  record JevModelTurn
    run: RunState
    request: <tpf.decision.DecisionRequest>

  record ActionTurn
    run: RunState
    action: string
    latencyMs: int64

  record ControlObservation
    run: RunState

  record PublishedFrame
    run: RunState

  record RunResult
    run: RunState
    reason: string

  union NextTurn
    model: ModelTurn
    large: LargeModelTurn
    jev: JevModelTurn
    action: ActionTurn
    done: RunResult

  union Continuation
    again: RunState
    done: RunResult

pipeline of RunResult: play
  query RunState using game.control@1 as "Observe control and time"
  choose ControlObservation using ChooseTurn as "Choose turn branch"
  match NextTurn
    // Prompt authority: dev.ghost.Observations.ACTION_PROMPT and optional CLUE_PROMPT.
    // ChooseTurn supplies the same question/criteria to all model bindings.
    model of Chosen: query ModelTurn using model.decide@1 (
      config = (request = request, completion = (field = result, run = run))
    ) as "Ask Tev1"
    large of Chosen: query LargeModelTurn using model4b.decide@1 (
      config = (request = request, completion = (field = result, run = run))
    ) as "Ask Tev1 4B"
    jev of Chosen: query JevModelTurn using ai-player-model-jev.decide@1 (
      config = (request = request, completion = (field = result, run = run))
    ) as "Ask Jev"
    action: bypass
    done: terminal
  validate Chosen using DecodeChoice as "Validate model choice"
  pipeline ActionTurn using apply-and-publish as "Apply and publish turn"
  match Continuation
    again: pipeline RunState using self as "Next turn"
    done: terminal

pipeline of Continuation: apply-and-publish
  apply ActionTurn using ApplyAction as "Shared action"
  command RunState using game.publish@1 (
    id = FrameCommandId,
    duplicates = RETURN_RECORDED
  ) as "Publish frame"
  continue PublishedFrame using ContinuePlay as "Continue or finish"

pipeline of RunResult: main
  pipeline RunState using play as "Play segment" terminal
