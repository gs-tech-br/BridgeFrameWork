program BridgeFramework.Tests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  {$IFDEF TESTINSIGHT}
  TestInsight.DUnitX,
  {$ENDIF}
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  DUnitX.TestFramework,
  Bridge.Tests.ColumnTypes in 'Bridge.Tests.ColumnTypes.pas',
  Tests.Shared in '..\ManualValidation\Tests.Shared.pas',
  Bridge.Tests.HttpServer in '..\Common\Bridge.Tests.HttpServer.pas',
  Bridge.Tests.RestPut in 'Bridge.Tests.RestPut.pas',
  Bridge.Tests.RestFilters in 'Bridge.Tests.RestFilters.pas',
  Bridge.Tests.RestPagination in 'Bridge.Tests.RestPagination.pas',
  Bridge.Tests.RestErrors in 'Bridge.Tests.RestErrors.pas',
  Bridge.Tests.MetaData in 'Bridge.Tests.MetaData.pas',
  Bridge.Tests.SqlGenerator in 'Bridge.Tests.SqlGenerator.pas',
  Bridge.Tests.Validation in 'Bridge.Tests.Validation.pas',
  Bridge.Tests.RttiHelper in 'Bridge.Tests.RttiHelper.pas',
  Bridge.Tests.Json in 'Bridge.Tests.Json.pas',
  Bridge.Tests.SafeSql in 'Bridge.Tests.SafeSql.pas',
  Bridge.Tests.Database in '..\Common\Bridge.Tests.Database.pas',
  Bridge.Tests.Persistence in 'Bridge.Tests.Persistence.pas',
  Bridge.Tests.Transactions in 'Bridge.Tests.Transactions.pas',
  Bridge.Tests.Audit in 'Bridge.Tests.Audit.pas',
  Bridge.Tests.CompositeKey in 'Bridge.Tests.CompositeKey.pas',
  Bridge.Tests.Relations in 'Bridge.Tests.Relations.pas',
  Bridge.Tests.ResponseProtection in 'Bridge.Tests.ResponseProtection.pas',
  Bridge.Tests.Threads in '..\Common\Bridge.Tests.Threads.pas',
  Bridge.Tests.ProbeConnection in '..\Common\Bridge.Tests.ProbeConnection.pas',
  Bridge.Tests.Pool in 'Bridge.Tests.Pool.pas',
  Bridge.Tests.Async in 'Bridge.Tests.Async.pas',
  Bridge.Tests.Concurrency in 'Bridge.Tests.Concurrency.pas',
  Bridge.Tests.OfflineConnections in '..\Common\Bridge.Tests.OfflineConnections.pas',
  Bridge.Tests.Dialects in 'Bridge.Tests.Dialects.pas',
  Bridge.Tests.PostgresServer in '..\Common\Bridge.Tests.PostgresServer.pas',
  Bridge.Tests.Postgres in 'Bridge.Tests.Postgres.pas';

{$R *.res}

var
  LRunner: ITestRunner;
  LResults: IRunResults;
  LLogger: ITestLogger;
  LNUnitLogger: ITestLogger;

begin
{$IFDEF TESTINSIGHT}
  TestInsight.DUnitX.RunRegisteredTests;
  Exit;
{$ENDIF}
  try
    TDUnitX.CheckCommandLine;

    LRunner := TDUnitX.CreateRunner;
    LRunner.UseRTTI := True;

    LLogger := TDUnitXConsoleLogger.Create(True);
    LRunner.AddLogger(LLogger);

    LNUnitLogger := TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile);
    LRunner.AddLogger(LNUnitLogger);

    LResults := LRunner.Execute;
    if not LResults.AllPassed then
      System.ExitCode := EXIT_ERRORS;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      System.ExitCode := EXIT_ERRORS;
    end;
  end;
end.
