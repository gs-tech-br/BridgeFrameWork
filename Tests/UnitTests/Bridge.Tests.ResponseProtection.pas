unit Bridge.Tests.ResponseProtection;

// Privileges of the response protection: cache, access to the fields, cursor and
// the resolver that reads the BRIDGE_* tables. The JSON output of the protected
// fields is in Bridge.Tests.Json.

interface

uses
  DUnitX.TestFramework,
  Bridge.MetaData.Attributes,
  Bridge.Connection.Interfaces,
  Bridge.ResponseProtection;

type
  [Entity('PROTECTED_LOT')]
  TProtectedLot = class
  private
    FId: Integer;
    FCost: Currency;
  public
    [Id(False)]
    [Column('ID')]
    property Id: Integer read FId write FId;
    [Column('TOTAL_COST')]
    [ProtectedField('lot.cost.view', pfRemove, 'financial')]
    property Cost: Currency read FCost write FCost;
  end;

  TCountingResolver = class(TInterfacedObject, IBridgePrivilegeResolver)
  private
    FCalls: Integer;
    FPrivileges: TArray<string>;
  public
    function GetPrivileges(ASubject: TBridgePrivilegeSubject): TArray<string>;
  end;

  [TestFixture]
  TPrivilegeTests = class
  private
    FResolver: TCountingResolver;
    procedure UseSubject(const AUserId, ATenantId: string);
    function CanSeeCost: Boolean;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Cache_ResolvesOnceForEachSubject;
    [Test]
    procedure InvalidateSubject_ResolvesAgain;
    [Test]
    procedure CacheTTL_Zero_AlwaysResolves;
    [Test]
    [TestCase('Property', 'Cost')]
    [TestCase('Column', 'TOTAL_COST')]
    [TestCase('Json', 'cost')]
    procedure CanAccessProperty_FollowsThePrivilege(const AName: string);
    [Test]
    procedure Cursor_LeavesTheProtectedFieldOut;
  end;

  [TestFixture]
  [Category('Database')]
  TDatabasePrivilegeTests = class
  private
    FConnection: IConnection;
    function PrivilegesOf(const AUserId, ATenantId: string): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Privileges_AreThoseOfTheUserAndTheTenant;
    [Test]
    procedure Deny_WinsOverAllow;
    [Test]
    procedure Inactive_GivesNothing;
    [Test]
    procedure UnknownOrHostileUser_GivesNothing;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  Bridge.Horse.Pagination,
  Bridge.Tests.Database,
  Tests.Shared;

{ TCountingResolver }

function TCountingResolver.GetPrivileges(ASubject: TBridgePrivilegeSubject): TArray<string>;
begin
  Inc(FCalls);
  Result := FPrivileges;
end;

{ TPrivilegeTests }

procedure TPrivilegeTests.Setup;
begin
  FResolver := TCountingResolver.Create;
  TBridgeResponseProtectionManager.SetPrivilegeResolver(FResolver);
  UseSubject('U1', 'T1');
end;

procedure TPrivilegeTests.TearDown;
begin
  TBridgeResponseProtectionManager.ClearCurrentSubject;
  TBridgeResponseProtectionManager.SetPrivilegeResolver(nil);
  TBridgeResponseProtectionManager.SetCacheTTL(300);
end;

procedure TPrivilegeTests.UseSubject(const AUserId, ATenantId: string);
begin
  TBridgeResponseProtectionManager.SetCurrentSubject(
    TBridgePrivilegeSubject.Create(AUserId, '', ATenantId, []));
end;

function TPrivilegeTests.CanSeeCost: Boolean;
begin
  Result := TBridgeResponseProtectionManager.CanAccessProperty(TProtectedLot, 'Cost');
end;

procedure TPrivilegeTests.Cache_ResolvesOnceForEachSubject;
begin
  FResolver.FPrivileges := ['lot.cost.view'];
  Assert.IsTrue(CanSeeCost);
  Assert.IsTrue(CanSeeCost);
  Assert.AreEqual(1, FResolver.FCalls);

  // The same user in another tenant does not inherit the cached privileges.
  FResolver.FPrivileges := [];
  UseSubject('U1', 'T2');
  Assert.IsFalse(CanSeeCost);
  Assert.AreEqual(2, FResolver.FCalls);
end;

procedure TPrivilegeTests.InvalidateSubject_ResolvesAgain;
begin
  FResolver.FPrivileges := ['lot.cost.view'];
  Assert.IsTrue(CanSeeCost);
  FResolver.FPrivileges := [];
  Assert.IsTrue(CanSeeCost, 'still cached');
  TBridgeResponseProtectionManager.InvalidateSubject('OTHER', 'T1');
  Assert.IsTrue(CanSeeCost, 'another subject');
  TBridgeResponseProtectionManager.InvalidateSubject('U1', 'T1');
  Assert.IsFalse(CanSeeCost, 'by user and tenant');

  FResolver.FPrivileges := ['lot.cost.view'];
  TBridgeResponseProtectionManager.InvalidateSubject('U1');
  Assert.IsTrue(CanSeeCost, 'by user in every tenant');
end;

procedure TPrivilegeTests.CacheTTL_Zero_AlwaysResolves;
begin
  TBridgeResponseProtectionManager.SetCacheTTL(0);
  FResolver.FPrivileges := ['lot.cost.view'];
  Assert.IsTrue(CanSeeCost);
  FResolver.FPrivileges := [];
  Assert.IsFalse(CanSeeCost);
end;

procedure TPrivilegeTests.CanAccessProperty_FollowsThePrivilege(const AName: string);
begin
  Assert.IsFalse(TBridgeResponseProtectionManager.CanAccessProperty(TProtectedLot, AName));
  Assert.IsTrue(TBridgeResponseProtectionManager.CanAccessProperty(TProtectedLot, 'Id'), 'not protected');

  FResolver.FPrivileges := ['LOT.COST.VIEW'];
  TBridgeResponseProtectionManager.ClearCache;
  Assert.IsTrue(TBridgeResponseProtectionManager.CanAccessProperty(TProtectedLot, AName));
end;

procedure TPrivilegeTests.Cursor_LeavesTheProtectedFieldOut;
var
  LLot, LDecoded: TProtectedLot;
begin
  LLot := TProtectedLot.Create;
  try
    LLot.Id := 10;
    LLot.Cost := 1500.75;
    LDecoded := THorseCursorPagination.DecodeCursor<TProtectedLot>(
      THorseCursorPagination.EncodeCursor(LLot, []));
    try
      Assert.IsNotNull(LDecoded);
      Assert.AreEqual(10, LDecoded.Id);
      Assert.IsTrue(LDecoded.Cost = 0, 'the cost is not in the cursor');
    finally
      LDecoded.Free;
    end;
  finally
    LLot.Free;
  end;
end;

{ TDatabasePrivilegeTests }

procedure TDatabasePrivilegeTests.Setup;
begin
  FConnection := CreateTestConnection;
  FConnection.Execute('CREATE TABLE BRIDGE_PRIVILEGE (ID INTEGER, CODE VARCHAR(60), ACTIVE INTEGER)');
  FConnection.Execute('CREATE TABLE BRIDGE_ROLE (ID INTEGER, ACTIVE INTEGER)');
  FConnection.Execute('CREATE TABLE BRIDGE_ROLE_PRIVILEGE (ROLE_ID INTEGER, PRIVILEGE_ID INTEGER, ' +
    'EFFECT VARCHAR(10), ACTIVE INTEGER)');
  FConnection.Execute('CREATE TABLE BRIDGE_USER_ROLE (USER_ID VARCHAR(60), ROLE_ID INTEGER, ' +
    'TENANT_ID VARCHAR(60), ACTIVE INTEGER)');

  FConnection.Execute('INSERT INTO BRIDGE_PRIVILEGE VALUES (1, ''Cost.View'', 1), (2, ''note.view'', 1), (3, ''off'', 0)');
  FConnection.Execute('INSERT INTO BRIDGE_ROLE VALUES (1, 1), (2, 1), (3, 0)');
  FConnection.Execute('INSERT INTO BRIDGE_ROLE_PRIVILEGE VALUES (1, 1, ''ALLOW'', 1), (1, 2, ''ALLOW'', 1), ' +
    '(1, 3, ''ALLOW'', 1), (2, 1, ''DENY'', 1), (3, 1, ''ALLOW'', 1)');
  FConnection.Execute('INSERT INTO BRIDGE_USER_ROLE VALUES (''U1'', 1, ''T1'', 1), (''U2'', 1, ''T1'', 1), ' +
    '(''U2'', 2, ''T1'', 1), (''U3'', 3, ''T1'', 1), (''U4'', 1, ''T1'', 0), (''U5'', 1, NULL, 1)');
end;

procedure TDatabasePrivilegeTests.TearDown;
begin
  FConnection := nil;
end;

function TDatabasePrivilegeTests.PrivilegesOf(const AUserId, ATenantId: string): string;
var
  LResolver: IBridgePrivilegeResolver;
  LSubject: TBridgePrivilegeSubject;
  LList: TStringList;
begin
  LResolver := TBridgeDatabasePrivilegeResolver.Create(FConnection);
  LList := TStringList.Create;
  LSubject := TBridgePrivilegeSubject.Create(AUserId, '', ATenantId, []);
  try
    LList.AddStrings(LResolver.GetPrivileges(LSubject));
    LList.Sort;
    Result := LList.CommaText;
  finally
    LSubject.Free;
    LList.Free;
  end;
end;

procedure TDatabasePrivilegeTests.Privileges_AreThoseOfTheUserAndTheTenant;
begin
  CheckText('cost.view,note.view', PrivilegesOf('U1', 'T1'));
  CheckText('', PrivilegesOf('U1', 'T2'), 'another tenant');
  CheckText('cost.view,note.view', PrivilegesOf('U5', 'T2'), 'role without a tenant');
end;

procedure TDatabasePrivilegeTests.Deny_WinsOverAllow;
begin
  CheckText('note.view', PrivilegesOf('U2', 'T1'));
end;

procedure TDatabasePrivilegeTests.Inactive_GivesNothing;
begin
  CheckText('', PrivilegesOf('U3', 'T1'), 'role');
  CheckText('', PrivilegesOf('U4', 'T1'), 'role of the user');
end;

procedure TDatabasePrivilegeTests.UnknownOrHostileUser_GivesNothing;
begin
  CheckText('', PrivilegesOf('NOBODY', 'T1'));
  CheckText('', PrivilegesOf('', 'T1'));
  CheckText('', PrivilegesOf('x'' OR ''1''=''1', 'T1'));
end;

initialization
  TDUnitX.RegisterTestFixture(TPrivilegeTests);
  TDUnitX.RegisterTestFixture(TDatabasePrivilegeTests);

end.
