unit Bridge.Tests.Threads;

// Helpers for the concurrency tests. Every wait has a limit, so a deadlock fails
// the test instead of hanging the run.

interface

uses
  System.SysUtils;

const
  // Far above what any step needs; only a deadlock reaches it.
  WAIT_LIMIT = 15000;

type
  ITestThread = interface
    ['{0B0E4C0C-6C1B-4B8B-9E0B-3B1B5B2F6A11}']
    procedure Execute(const AWork: TProc);
    /// <summary>
    /// Waits for the end of the work. False when the time ran out.
    /// </summary>
    function Finished(ATimeout: Cardinal = WAIT_LIMIT): Boolean;
    /// <summary>
    /// Waits for the end of the work and fails the test if it raised or did not end.
    /// </summary>
    procedure Check;
    function Error: string;
  end;

function StartThread(const AWork: TProc): ITestThread;

/// <summary>
/// Runs the work in ACount threads that begin at the same moment. The work receives
/// the index of its thread. An exception in any of them fails the test.
/// </summary>
procedure RunTogether(ACount: Integer; const AWork: TProc<Integer>);

/// <summary>
/// The check to use inside a thread: Assert is only for the thread of the test.
/// </summary>
procedure Require(ACondition: Boolean; const AMessage: string);

/// <summary>
/// Waits for a condition that another thread makes true.
/// </summary>
procedure WaitUntil(const ACondition: TFunc<Boolean>; const AMessage: string);

/// <summary>
/// The same, delivering meanwhile what was sent to the main thread by TThread.Queue.
/// </summary>
procedure PumpUntil(const ACondition: TFunc<Boolean>; const AMessage: string);

/// <summary>
/// Bytes in use according to the memory manager.
/// </summary>
function AllocatedBytes: Int64;

/// <summary>
/// Repeats the action and fails if the memory keeps growing. A leak grows in every
/// round; a cache or a buffer stops growing, so one steady round is enough.
/// </summary>
procedure CheckNoGrowth(ACount: Integer; const AAction: TProc);

implementation

uses
  System.Classes,
  System.Diagnostics,
  System.SyncObjs,
  DUnitX.TestFramework;

type
  TTestThread = class(TInterfacedObject, ITestThread)
  private
    FDone: TEvent;
    FError: string;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Execute(const AWork: TProc);
    function Finished(ATimeout: Cardinal): Boolean;
    procedure Check;
    function Error: string;
  end;

  IStartGate = interface
    ['{5F1F6E0D-94A0-4E0B-A8C6-7B0B5A0C2D22}']
    procedure Pass;
    procedure WaitReady(ACount: Integer);
    procedure Open;
  end;

  TStartGate = class(TInterfacedObject, IStartGate)
  private
    FReady: Integer;
    FOpen: Integer;
  public
    procedure Pass;
    procedure WaitReady(ACount: Integer);
    procedure Open;
  end;

{ TTestThread }

constructor TTestThread.Create;
begin
  inherited Create;
  FDone := TEvent.Create(nil, True, False, '');
end;

destructor TTestThread.Destroy;
begin
  FDone.Free;
  inherited;
end;

procedure TTestThread.Execute(const AWork: TProc);
begin
  try
    AWork();
  except
    on E: Exception do
      FError := E.ClassName + ': ' + E.Message;
  end;
  FDone.SetEvent;
end;

function TTestThread.Finished(ATimeout: Cardinal): Boolean;
begin
  Result := FDone.WaitFor(ATimeout) = wrSignaled;
end;

procedure TTestThread.Check;
begin
  Assert.IsTrue(Finished(WAIT_LIMIT), 'the thread did not finish');
  Assert.IsTrue(FError.IsEmpty, FError);
end;

function TTestThread.Error: string;
begin
  Result := FError;
end;

function StartThread(const AWork: TProc): ITestThread;
var
  LThread: ITestThread;
  LWork: TProc;
begin
  LThread := TTestThread.Create;
  LWork := AWork;
  TThread.CreateAnonymousThread(
    procedure
    begin
      LThread.Execute(LWork);
    end).Start;
  Result := LThread;
end;

{ TStartGate }

procedure TStartGate.Pass;
begin
  TInterlocked.Increment(FReady);
  while TInterlocked.CompareExchange(FOpen, 0, 0) = 0 do
    TThread.Yield;
end;

procedure TStartGate.WaitReady(ACount: Integer);
begin
  WaitUntil(
    function: Boolean
    begin
      Result := TInterlocked.CompareExchange(FReady, 0, 0) = ACount;
    end, 'the threads did not start');
end;

procedure TStartGate.Open;
begin
  TInterlocked.Exchange(FOpen, 1);
end;

function StartAtGate(const AGate: IStartGate; AIndex: Integer; const AWork: TProc<Integer>): ITestThread;
var
  LGate: IStartGate;
  LWork: TProc<Integer>;
begin
  LGate := AGate;
  LWork := AWork;
  Result := StartThread(
    procedure
    begin
      LGate.Pass;
      LWork(AIndex);
    end);
end;

procedure RunTogether(ACount: Integer; const AWork: TProc<Integer>);
var
  LGate: IStartGate;
  LThreads: TArray<ITestThread>;
  I: Integer;
begin
  LGate := TStartGate.Create;
  SetLength(LThreads, ACount);
  try
    for I := 0 to ACount - 1 do
      LThreads[I] := StartAtGate(LGate, I, AWork);
    LGate.WaitReady(ACount);
  finally
    LGate.Open;
  end;
  // All of them end before a failure is reported: they use what the test frees.
  for I := 0 to ACount - 1 do
    Assert.IsTrue(LThreads[I].Finished, Format('thread %d did not finish', [I]));
  for I := 0 to ACount - 1 do
    Assert.IsTrue(LThreads[I].Error.IsEmpty, Format('thread %d: %s', [I, LThreads[I].Error]));
end;

procedure Require(ACondition: Boolean; const AMessage: string);
begin
  if not ACondition then
    raise Exception.Create(AMessage);
end;

procedure WaitUntil(const ACondition: TFunc<Boolean>; const AMessage: string);
begin
  Assert.IsTrue(TSpinWait.SpinUntil(ACondition, Cardinal(WAIT_LIMIT)), AMessage);
end;

procedure PumpUntil(const ACondition: TFunc<Boolean>; const AMessage: string);
var
  LWatch: TStopwatch;
begin
  LWatch := TStopwatch.StartNew;
  while not ACondition() do
  begin
    Assert.IsTrue(LWatch.ElapsedMilliseconds < WAIT_LIMIT, AMessage);
    CheckSynchronize(10);
  end;
end;

{$WARN SYMBOL_PLATFORM OFF}
function AllocatedBytes: Int64;
var
  LState: TMemoryManagerState;
  I: Integer;
begin
  GetMemoryManagerState(LState);
  Result := Int64(LState.TotalAllocatedMediumBlockSize) + Int64(LState.TotalAllocatedLargeBlockSize);
  for I := Low(LState.SmallBlockTypeStates) to High(LState.SmallBlockTypeStates) do
    Result := Result + Int64(LState.SmallBlockTypeStates[I].AllocatedBlockCount) *
      Int64(LState.SmallBlockTypeStates[I].InternalBlockSize);
end;
{$WARN SYMBOL_PLATFORM DEFAULT}

procedure CheckNoGrowth(ACount: Integer; const AAction: TProc);
const
  ROUNDS = 4;
var
  LBefore, LGrowth, LSmallest: Int64;
  LRound, I: Integer;
begin
  for I := 1 to ACount do
    AAction();
  LSmallest := High(Int64);
  for LRound := 1 to ROUNDS do
  begin
    LBefore := AllocatedBytes;
    for I := 1 to ACount do
      AAction();
    LGrowth := AllocatedBytes - LBefore;
    if LGrowth < LSmallest then
      LSmallest := LGrowth;
  end;
  // The smallest object takes 16 bytes: one leaked in each repetition is noticed.
  Assert.IsTrue(LSmallest < Int64(ACount) * 8,
    Format('%d repetitions leave at least %d bytes in memory', [ACount, LSmallest]));
end;

end.
