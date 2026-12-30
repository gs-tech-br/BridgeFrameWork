unit Bridge.Tests.HttpServer;

// One Horse server for every HTTP fixture: Horse keeps its routes, port and
// middlewares in class variables, so fixtures cannot each own a server.

interface

uses
  System.Classes,
  System.Net.HttpClient;

type
  TTestHttpServer = class
  private
    class var FThread: TThread;
    class var FClient: THTTPClient;
    class procedure Stop;
  public
    /// <summary>
    /// Starts the server on the first call. Call it before registering routes.
    /// </summary>
    class procedure Start;

    class function Send(const AMethod, APath: string; const ABody: string = ''): Integer; overload;
    class function Send(const AMethod, APath, ABody: string; out AResponse: string): Integer; overload;

    /// <summary>
    /// Percent-encodes every byte, so any text can be a query name or value.
    /// </summary>
    class function Encode(const AText: string): string;
  end;

implementation

uses
  System.SysUtils,
  System.SyncObjs,
  Horse,
  Horse.Jhonson;

const
  TEST_PORT = 19471;

class procedure TTestHttpServer.Start;
var
  LReady: TEvent;
  LThread: TThread;
begin
  if Assigned(FThread) then
    Exit;

  THorse.Use(Jhonson);

  LReady := TEvent.Create;
  try
    THorse.Host := '127.0.0.1';
    THorse.Port := TEST_PORT;
    THorse.OnListen :=
      procedure
      begin
        LReady.SetEvent;
      end;

    // In a console application Listen blocks until StopListen.
    LThread := TThread.CreateAnonymousThread(
      procedure
      begin
        THorse.Listen;
      end);
    LThread.FreeOnTerminate := False;
    LThread.Start;
    if LReady.WaitFor(10000) <> wrSignaled then
      raise Exception.CreateFmt('Test server did not start on port %d', [TEST_PORT]);
  finally
    LReady.Free;
  end;

  // Assigned only after a successful start: when the port is taken, Horse waits
  // for console input and Stop would wait for that thread forever.
  FThread := LThread;
  FClient := THTTPClient.Create;
end;

class procedure TTestHttpServer.Stop;
begin
  if not Assigned(FThread) then
    Exit;

  THorse.StopListen;
  FThread.WaitFor;
  FreeAndNil(FThread);
  FreeAndNil(FClient);
end;

class function TTestHttpServer.Send(const AMethod, APath, ABody: string): Integer;
var
  LResponse: string;
begin
  Result := Send(AMethod, APath, ABody, LResponse);
end;

class function TTestHttpServer.Send(const AMethod, APath, ABody: string;
  out AResponse: string): Integer;
var
  LBody: TStringStream;
  LRequest: IHTTPRequest;
  LResponse: IHTTPResponse;
begin
  LBody := TStringStream.Create(ABody, TEncoding.UTF8);
  try
    LRequest := FClient.GetRequest(AMethod, Format('http://127.0.0.1:%d%s', [TEST_PORT, APath]));
    if not ABody.IsEmpty then
    begin
      LRequest.SourceStream := LBody;
      LRequest.AddHeader('Content-Type', 'application/json');
    end;
    LResponse := FClient.Execute(LRequest);
    AResponse := LResponse.ContentAsString;
    Result := LResponse.StatusCode;
  finally
    LBody.Free;
  end;
end;

class function TTestHttpServer.Encode(const AText: string): string;
var
  LByte: Byte;
begin
  Result := '';
  for LByte in TEncoding.UTF8.GetBytes(AText) do
    Result := Result + '%' + IntToHex(LByte, 2);
end;

initialization

finalization
  TTestHttpServer.Stop;

end.
