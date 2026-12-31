unit Bridge.Connection.Generator.MySQL;

interface

uses
  Bridge.Connection.Generator.Base,
  Bridge.Connection.Generator.Interfaces;

type
  TMySQLGenerator = class(TBaseSQLGenerator)
  public
    function GetLastInsertIdSQL: string; override;
  end;

implementation

{ TMySQLGenerator }

function TMySQLGenerator.GetLastInsertIdSQL: string;
begin
  Result := 'SELECT LAST_INSERT_ID() AS ID';
end;

end.
