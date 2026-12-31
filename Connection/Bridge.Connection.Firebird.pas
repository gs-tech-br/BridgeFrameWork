unit Bridge.Connection.Firebird;

interface

uses
  System.Classes,
  System.Generics.Collections,
  System.Rtti,
  System.SysUtils,
  System.TypInfo,
  Data.DB,
  FireDAC.Comp.Client,
  FireDAC.Comp.UI,
  FireDAC.DApt,
  FireDAC.Phys,
  FireDAC.Phys.FB,
  FireDAC.Phys.FBDef,
  FireDAC.Stan.Async,
  FireDAC.Stan.Def,
  FireDAC.Stan.Option,
  FireDAC.Stan.Param,
  FireDAC.Stan.Pool,
  Bridge.Connection.Base,
  Bridge.Connection.Interfaces,
  Bridge.Connection.Types,
  Bridge.Connection.Data,
  Bridge.Driver.Config,
  Bridge.MetaData.Attributes,
  Bridge.MetaData.Manager,
  Bridge.MetaData.ScriptGenerator,
  Bridge.Connection.Log.Manager,
  Bridge.FastRtti,
  Bridge.Connection.Utils,
  Bridge.Connection.Generator.Interfaces;

type
  TConnectionFirebird = class(TBaseConnection)
  strict private
    FDriverLink: TFDPhysFBDriverLink;
  protected
    function CreateConnection: TFDConnection; override;
    procedure ConfigureDriver; override;
  public
    constructor Create(ACredentials: IConnectionCredentialsProvider;
      ADriverConfig: IDriverConfigProvider;
      ASQLGenerator: ISQLGenerator = nil); override;
    destructor Destroy; override;

    function getSeq(const ATable, AColumnName: string): Variant; override;
    function getId(const ATable: string): Integer; override;
    function getColumns(const ATable: string): TStringList; override;
  end;

implementation

uses
  Bridge.Connection.Factory,
  Bridge.Connection.Generator.Firebird;

{ TConnectionFirebird }

constructor TConnectionFirebird.Create(ACredentials: IConnectionCredentialsProvider;
  ADriverConfig: IDriverConfigProvider;
  ASQLGenerator: ISQLGenerator);
begin
  if not Assigned(ASQLGenerator) then
    ASQLGenerator := TFirebirdGenerator.Create;

  inherited Create(ACredentials, ADriverConfig, ASQLGenerator);
  
  if not Assigned(FDriverConfig) then
    FDriverConfig := TDefaultDriverConfig.Create(dtFirebird);

  ConfigureDriver;
  FConnection := Self.CreateConnection;
end;

destructor TConnectionFirebird.Destroy;
begin
  // The connection uses the driver until it closes.
  FreeAndNil(FConnection);
  FDriverLink.Free;
  inherited;
end;

procedure TConnectionFirebird.ConfigureDriver;
begin
  FDriverLink := TFDPhysFBDriverLink.Create(nil);

  if FDriverConfig.GetVendorLib <> '' then
    FDriverLink.VendorLib := FDriverConfig.GetVendorLib;

  if FDriverConfig.GetVendorHome <> '' then
    FDriverLink.VendorHome := FDriverConfig.GetVendorHome;

  FWaitCursor := TFDGUIxWaitCursor.Create(nil);
  FWaitCursor.Provider := 'Console';
end;

function TConnectionFirebird.CreateConnection: TFDConnection;
begin
  Result := TFDConnection.Create(nil);
  try
    Result.DriverName := 'FB';
    Result.Params.Values['Server'] := FCredentials.GetServer;
    Result.Params.Values['Port'] := FCredentials.GetPort;
    Result.Params.Database := FCredentials.GetDatabase;
    Result.Params.UserName := FCredentials.GetUserName;
    Result.Params.Password := FCredentials.GetPassword;
    Result.LoginPrompt := False;
    // FireDAC would commit a transaction left open.
    Result.TxOptions.DisconnectAction := xdRollback;
    Result.Connected := True;
  except
    Result.Free;
    raise;
  end;
end;

function TConnectionFirebird.getColumns(const ATable: string): TStringList;
const
  LSQL = 
    'SELECT ' +
    '  R.RDB$FIELD_NAME AS COLUMN_NAME ' +
    'FROM ' +
    '  RDB$RELATION_FIELDS R ' +
    'WHERE ' +
    '  R.RDB$RELATION_NAME = %s';
var
  LQuery: TFDQuery;
  LCachedList: TStringList;
  LTableNameKey: string;
  LField: TField;
begin
  LTableNameKey := UpperCase(ATable);

  if not FCacheColumns.TryGetValue(LTableNameKey, LCachedList) then
  begin
    LCachedList := TStringList.Create;
    // The catalog keeps in upper case the names written without quotes.
    LQuery := Self.CreateDataSet(Format(LSQL, [QuotedStr(LTableNameKey)]));
    try
      LQuery.Open;
      LQuery.First;
      LField := LQuery.FieldByName('COLUMN_NAME');
      while not LQuery.Eof do
      begin
        LCachedList.Add(Trim(LField.AsString));
        LQuery.Next;
      end;
      FCacheColumns.Add(LTableNameKey, LCachedList);
    finally
      FreeAndNil(LQuery);
    end;
  end;

  Result := TStringList.Create;
  Result.Assign(LCachedList);
end;

function TConnectionFirebird.getId(const ATable: string): Integer;
var
  LQuery: TFDQuery;
begin
  LQuery := Self.CreateDataSet(Format('SELECT MAX(ID) AS ID FROM %s', [ATable]));
  try
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsInteger;
  finally
    FreeAndNil(LQuery);
  end;
end;

function TConnectionFirebird.getSeq(const ATable, AColumnName: string): Variant;
var
  LValue: Variant;
begin
  Self.Execute(Format('SELECT (COALESCE(MAX(%s), 0) + 1) AS SEQUENCE FROM %s', [AColumnName, ATable]), LValue);
  Result := LValue;
end;

initialization
  TConnectionFactory.RegisterConnection(dbFirebird, TConnectionFirebird);

end.
