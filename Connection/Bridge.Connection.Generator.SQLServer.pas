unit Bridge.Connection.Generator.SQLServer;

interface

uses
  System.Math,
  System.SysUtils,
  Bridge.Connection.Types,
  Bridge.Connection.Generator.Base,
  Bridge.MetaData.ScriptGenerator,
  Bridge.MetaData.Manager,
  Bridge.MetaData.Attributes;

type
  TSQLServerGenerator = class(TBaseSQLGenerator)
  protected
    function GetQuotedTableName(const AObject: TObject; const AMetaDataGenerator: TMetaDataScriptGenerator): string; override;
  public
    function GenerateInsert(const AObject: TObject; const AMetaDataGenerator: TMetaDataScriptGenerator): TDBCommand; override;
    function GetLimitSQL(const ASQL: string; AFetch, AOffset: Integer): string; override;
    function GetLimitClause(AFetch: Integer; AOffset: Integer = NO_OFFSET): string; override;

    /// <summary>
    /// Delimits each part of the name: schema.table becomes [schema].[table]. A name that
    /// already has delimiters is not changed.
    /// </summary>
    class function QuoteName(const AName: string): string; static;
    /// <summary>
    /// SQL Server only accepts OFFSET ... FETCH after ORDER BY. A query without it gets an
    /// ORDER BY that sorts nothing: the order of the rows remains undefined.
    /// </summary>
    class function EnsureOrderBy(const ASQL: string): string; static;
  end;

implementation

/// <summary>
/// Looks for the ORDER BY of the query itself: those inside parentheses, texts, delimited
/// names and comments do not count.
/// </summary>
function HasOrderBy(const ASQL: string): Boolean;
var
  LIndex, LStart, LDepth: Integer;
  LAfterOrder: Boolean;
  LWord: string;

  function Next(AChar: Char): Boolean;
  begin
    Result := (LIndex < Length(ASQL)) and (ASQL[LIndex + 1] = AChar);
  end;

  // A doubled delimiter only starts another text at once: the result is the same.
  procedure SkipTo(const AEnd: string);
  var
    LEnd: Integer;
  begin
    LEnd := Pos(AEnd, ASQL, LIndex + 1);
    if LEnd = 0 then
      LIndex := Length(ASQL)
    else
      LIndex := LEnd + Length(AEnd) - 1;
  end;

begin
  Result := False;
  LDepth := 0;
  LAfterOrder := False;
  LIndex := 1;
  while LIndex <= Length(ASQL) do
  begin
    if CharInSet(ASQL[LIndex], ['A'..'Z', 'a'..'z', '_', '@', '#']) then
    begin
      LStart := LIndex;
      while (LIndex < Length(ASQL)) and
        CharInSet(ASQL[LIndex + 1], ['A'..'Z', 'a'..'z', '0'..'9', '_', '@', '#', '$']) do
        Inc(LIndex);
      LWord := Copy(ASQL, LStart, LIndex - LStart + 1);
      if (LDepth = 0) and LAfterOrder and SameText(LWord, 'BY') then
        Exit(True);
      LAfterOrder := SameText(LWord, 'ORDER');
    end
    else if (ASQL[LIndex] = '-') and Next('-') then
      SkipTo(#10)
    else if (ASQL[LIndex] = '/') and Next('*') then
      SkipTo('*/')
    else if ASQL[LIndex] > ' ' then
    begin
      LAfterOrder := False;
      case ASQL[LIndex] of
        '(': Inc(LDepth);
        ')': Dec(LDepth);
        '''': SkipTo('''');
        '"': SkipTo('"');
        '[': SkipTo(']');
      end;
    end;
    Inc(LIndex);
  end;
end;

{ TSQLServerGenerator }

function TSQLServerGenerator.GetQuotedTableName(const AObject: TObject; const AMetaDataGenerator: TMetaDataScriptGenerator): string;
begin
  Result := QuoteName(inherited GetQuotedTableName(AObject, AMetaDataGenerator));
end;

class function TSQLServerGenerator.QuoteName(const AName: string): string;
begin
  if AName.Contains('[') or AName.Contains('"') then
    Exit(AName);
  Result := '[' + AName.Replace('.', '].[', [rfReplaceAll]) + ']';
end;

class function TSQLServerGenerator.EnsureOrderBy(const ASQL: string): string;
begin
  Result := ASQL;
  if not HasOrderBy(ASQL) then
    Result := Result + ' ORDER BY (SELECT NULL)';
end;

function TSQLServerGenerator.GetLimitSQL(const ASQL: string; AFetch, AOffset: Integer): string;
begin
  Result := inherited GetLimitSQL(EnsureOrderBy(ASQL), AFetch, AOffset);
end;

function TSQLServerGenerator.GetLimitClause(AFetch, AOffset: Integer): string;
begin
  // SQL Server 2012 or later, always after ORDER BY.
  Result := Format(' OFFSET %d ROWS FETCH NEXT %d ROWS ONLY', [Max(AOffset, 0), AFetch]);
end;

function TSQLServerGenerator.GenerateInsert(const AObject: TObject; const AMetaDataGenerator: TMetaDataScriptGenerator): TDBCommand;
const
  LInsertWithResult = 'INSERT INTO %s (%s) OUTPUT INSERTED.%s VALUES (%s);';
var
  LScript: TScriptInsert;
  LPrimaryKey: string;
  LPkFieldName: string;
  LMetaData: TEntityMetaData;
  LTableName: string;
begin
  LMetaData := TMetaDataManager.Instance.GetMetaData(AObject);
  
  if TMetaDataManager.Instance.IsAutoIncrement(AObject) then
  begin
    if not Assigned(LMetaData.PrimaryKeyField) then
      raise EBridgeConnectionError.CreateFmt('A classe %s does not have a primary key defined ([Id]).', [AObject.ClassName]);
      
    LTableName := GetQuotedTableName(AObject, AMetaDataGenerator);
    LScript := AMetaDataGenerator.GenerateInsertScript(AObject);
    
    LPkFieldName := LMetaData.PrimaryKeyField.Name.Substring(1);
    LPrimaryKey := TMetaDataManager.Instance.GetColumnName(AObject, LPkFieldName);

    Result.SQL := Format(LInsertWithResult, [LTableName, LScript.Fields, LPrimaryKey, LScript.Params]);
    Result.Params := LScript.ParamValues;
  end
  else
  begin
    Result := inherited GenerateInsert(AObject, AMetaDataGenerator);
  end;
end;

end.
