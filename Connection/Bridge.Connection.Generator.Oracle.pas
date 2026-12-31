unit Bridge.Connection.Generator.Oracle;

interface

uses
  Bridge.Connection.Generator.Base;

type
  TOracleGenerator = class(TBaseSQLGenerator)
  public
    function GetLimitClause(AFetch: Integer; AOffset: Integer = NO_OFFSET): string; override;
  end;

implementation

uses
  System.Math,
  System.SysUtils;

{ TOracleGenerator }

function TOracleGenerator.GetLimitClause(AFetch, AOffset: Integer): string;
begin
  // Oracle 12c (12.1) or later. ORDER BY is optional.
  Result := Format(' OFFSET %d ROWS FETCH NEXT %d ROWS ONLY', [Max(AOffset, 0), AFetch]);
end;

end.
