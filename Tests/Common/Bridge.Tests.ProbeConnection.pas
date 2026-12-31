unit Bridge.Tests.ProbeConnection;

// A SQLite connection in memory that counts its instances. The factory, and so the
// pool and the singleton, create it while it is installed.

interface

uses
  System.SysUtils,
  FireDAC.Comp.Client,
  Bridge.Connection.Interfaces,
  Bridge.Connection.Data,
  Bridge.Connection.SQLite,
  Bridge.Connection.Generator.Interfaces,
  Bridge.Driver.Config;

type
  TProbeConnection = class(TConnectionSQLite)
  private
    class var FCreated: Integer;
    class var FLive: Integer;
    // Alive before Install, such as the one of TConnectionSingleton.
    class var FLiveBefore: Integer;
  protected
    function CreateConnection: TFDConnection; override;
  public
    // Runs before the connection opens; it may wait or raise.
    class var OnConnecting: TProc;
    // Runs in each new connection.
    class var InitialSQL: string;
  public
    // For the test to mark who is using it.
    InUse: Integer;

    constructor Create(ACredentials: IConnectionCredentialsProvider;
      ADriverConfig: IDriverConfigProvider;
      ASQLGenerator: ISQLGenerator = nil); override;
    destructor Destroy; override;

    class function New: IConnection;

    class procedure Install;
    class procedure Uninstall;
    /// <summary>
    /// Takes the idle connections out of the pool, which has no method for that.
    /// </summary>
    class procedure DrainPool;

    class function CreatedCount: Integer;
    class function LiveCount: Integer;
    /// <summary>
    /// Waits for the instances to be freed: a thread may still hold the last reference.
    /// </summary>
    class procedure WaitLiveCount(AExpected: Integer);
    /// <summary>
    /// Waits until the pool has every connection created since Install, except the AHeld ones the test keeps.
    /// </summary>
    class procedure WaitAllReturned(AHeld: Integer = 0);
  end;

implementation

uses
  System.Generics.Collections,
  System.SyncObjs,
  DUnitX.TestFramework,
  Bridge.Connection.Factory,
  Bridge.Connection.Pool,
  Bridge.Tests.Database;

constructor TProbeConnection.Create(ACredentials: IConnectionCredentialsProvider;
  ADriverConfig: IDriverConfigProvider; ASQLGenerator: ISQLGenerator);
var
  LCredentials: IConnectionCredentialsProvider;
begin
  TInterlocked.Increment(FCreated);
  TInterlocked.Increment(FLive);
  LCredentials := TFileCredentialsProvider.Create(':memory:');
  inherited Create(LCredentials, ADriverConfig, ASQLGenerator);
  if not InitialSQL.IsEmpty then
    Execute(InitialSQL);
end;

destructor TProbeConnection.Destroy;
begin
  inherited;
  TInterlocked.Decrement(FLive);
end;

function TProbeConnection.CreateConnection: TFDConnection;
begin
  if Assigned(OnConnecting) then
    OnConnecting();
  Result := inherited CreateConnection;
end;

class function TProbeConnection.New: IConnection;
begin
  Result := TProbeConnection.Create(nil, nil, nil);
end;

class procedure TProbeConnection.Install;
begin
  OnConnecting := nil;
  InitialSQL := '';
  TConnectionFactory.RegisterConnection(dbSQLite, TProbeConnection);
  DrainPool;
  FLiveBefore := LiveCount;
end;

class procedure TProbeConnection.Uninstall;
begin
  OnConnecting := nil;
  InitialSQL := '';
  DrainPool;
  TConnectionFactory.RegisterConnection(dbSQLite, TConnectionSQLite);
end;

class procedure TProbeConnection.DrainPool;
var
  LTaken: TList<IConnection>;
  LBefore: Integer;
begin
  LTaken := TList<IConnection>.Create;
  try
    repeat
      LBefore := CreatedCount;
      LTaken.Add(TConnectionPool.GetInstance.AcquireConnection);
    until CreatedCount > LBefore;
  finally
    LTaken.Free;
  end;
end;

class function TProbeConnection.CreatedCount: Integer;
begin
  Result := TInterlocked.CompareExchange(FCreated, 0, 0);
end;

class function TProbeConnection.LiveCount: Integer;
begin
  Result := TInterlocked.CompareExchange(FLive, 0, 0);
end;

// Takes all the idle connections, counts them and puts them back.
function CountIdle: Integer;
var
  LTaken: TList<IConnection>;
  LBefore, I: Integer;
begin
  LTaken := TList<IConnection>.Create;
  try
    repeat
      LBefore := TProbeConnection.CreatedCount;
      LTaken.Add(TConnectionPool.GetInstance.AcquireConnection);
    until TProbeConnection.CreatedCount > LBefore;
    // The last one is new: the pool was empty.
    Result := LTaken.Count - 1;
    for I := 0 to Result - 1 do
      TConnectionPool.GetInstance.ReleaseConnection(LTaken[I]);
  finally
    LTaken.Free;
  end;
end;

class procedure TProbeConnection.WaitAllReturned(AHeld: Integer);
begin
  Assert.IsTrue(TSpinWait.SpinUntil(
    function: Boolean
    var
      LLive: Integer;
    begin
      LLive := LiveCount;
      Result := CountIdle = LLive - FLiveBefore - AHeld;
    end, Cardinal(15000)), 'connections not returned to the pool');
end;

class procedure TProbeConnection.WaitLiveCount(AExpected: Integer);
begin
  TSpinWait.SpinUntil(
    function: Boolean
    begin
      Result := LiveCount = AExpected;
    end, Cardinal(3000));
  Assert.AreEqual(AExpected, LiveCount, 'connections in memory');
end;

end.
