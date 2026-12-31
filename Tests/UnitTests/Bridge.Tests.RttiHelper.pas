unit Bridge.Tests.RttiHelper;

// TRttiHelper: constructors chosen by parameter, properties and interfaces.

interface

uses
  DUnitX.TestFramework,
  Bridge.Connection.Interfaces;

type
  IRttiService = interface
    ['{6D0B5C1E-3B57-4C0E-9E53-0B1B4E1F7A11}']
    function Code: Integer;
  end;

  IRttiOther = interface
    ['{0E4C2B7A-54B1-4E0F-8C62-7E1D0A9B3C22}']
  end;

  TRttiService = class(TInterfacedObject, IRttiService)
  public
    function Code: Integer;
  end;

  TRttiSample = class
  private
    FText: string;
    FNumber: Integer;
  public
    constructor Create; overload;
    constructor Create(const AText: string); overload;
    constructor Create(ANumber: Integer); overload;
    constructor Create(const AText: string; ANumber: Integer); overload;
    property Text: string read FText write FText;
    property Number: Integer read FNumber write FNumber;
    property ReadOnlyNumber: Integer read FNumber;
  end;

  TRttiFailing = class
  public
    constructor Create;
  end;

  TRttiServiceHolder = class
  private
    FService: IRttiService;
  public
    constructor Create(const AService: IRttiService);
    property Service: IRttiService read FService;
  end;

  TRttiConnectionHolder = class
  private
    FConnection: IConnection;
  public
    constructor Create(AConnection: IConnection);
    property Connection: IConnection read FConnection;
  end;

  [TestFixture]
  TRttiHelperTests = class
  public
    [Test]
    procedure Constructor_WithoutParameters;
    [Test]
    procedure Constructor_IsChosenByParameterType;
    [Test]
    procedure Constructor_IsChosenByParameterCount;
    [Test]
    procedure Constructor_UnknownCount_Raises;
    [Test]
    procedure Constructor_KeepsTheOriginalException;

    [Test]
    procedure ConstructorWithInterface_ReceivesTheInterface;
    [Test]
    procedure ConstructorWithInterface_ReceivesTheConnection;
    [Test]
    procedure ConstructorWithInterface_NilInterface_IsPassed;
    [Test]
    procedure ConstructorWithInterface_NotAccepted_Raises;

    [Test]
    procedure FindConstructor_ComparesTypes;

    [Test]
    procedure Properties_AreListed;
    [Test]
    procedure PropertyValue_ReadsAndWrites;
    [Test]
    procedure PropertyValue_UnknownName_Raises;
    [Test]
    procedure PropertyValue_WrongType_Raises;

    [Test]
    procedure ImplementsInterface_ChecksTheGuid;
  end;

implementation

uses
  System.SysUtils,
  System.Rtti,
  Bridge.RttiHelper,
  Tests.Shared;

{ TRttiService }

function TRttiService.Code: Integer;
begin
  Result := 42;
end;

{ TRttiSample }

constructor TRttiSample.Create;
begin
  inherited Create;
  FText := 'default';
end;

constructor TRttiSample.Create(const AText: string);
begin
  inherited Create;
  FText := AText;
end;

constructor TRttiSample.Create(ANumber: Integer);
begin
  inherited Create;
  FNumber := ANumber;
end;

constructor TRttiSample.Create(const AText: string; ANumber: Integer);
begin
  inherited Create;
  FText := AText;
  FNumber := ANumber;
end;

{ TRttiFailing }

constructor TRttiFailing.Create;
begin
  inherited Create;
  raise EArgumentException.Create('refused');
end;

{ TRttiServiceHolder }

constructor TRttiServiceHolder.Create(const AService: IRttiService);
begin
  inherited Create;
  FService := AService;
end;

{ TRttiConnectionHolder }

constructor TRttiConnectionHolder.Create(AConnection: IConnection);
begin
  inherited Create;
  FConnection := AConnection;
end;

{ TRttiHelperTests }

procedure TRttiHelperTests.Constructor_WithoutParameters;
var
  LSample: TRttiSample;
begin
  LSample := TRttiHelper.InvokeConstructor(TRttiSample) as TRttiSample;
  try
    Assert.AreEqual('default', LSample.Text);
  finally
    LSample.Free;
  end;
end;

procedure TRttiHelperTests.Constructor_IsChosenByParameterType;
var
  LSample: TRttiSample;
begin
  // Two constructors take one parameter: whatever their order, both must work.
  LSample := TRttiHelper.InvokeConstructor(TRttiSample, [TValue.From<string>('abc')]) as TRttiSample;
  try
    Assert.AreEqual('abc', LSample.Text);
  finally
    LSample.Free;
  end;

  LSample := TRttiHelper.InvokeConstructor(TRttiSample, [TValue.From<Integer>(7)]) as TRttiSample;
  try
    Assert.AreEqual(7, LSample.Number);
  finally
    LSample.Free;
  end;
end;

procedure TRttiHelperTests.Constructor_IsChosenByParameterCount;
var
  LSample: TRttiSample;
begin
  LSample := TRttiHelper.InvokeConstructor(TRttiSample,
    [TValue.From<string>('abc'), TValue.From<Integer>(7)]) as TRttiSample;
  try
    Assert.AreEqual('abc', LSample.Text);
    Assert.AreEqual(7, LSample.Number);
  finally
    LSample.Free;
  end;
end;

procedure TRttiHelperTests.Constructor_UnknownCount_Raises;
begin
  Assert.WillRaise(
    procedure
    begin
      TRttiHelper.InvokeConstructor(TRttiSample,
        [TValue.From<Integer>(1), TValue.From<Integer>(2), TValue.From<Integer>(3)]);
    end,
    Exception);
end;

procedure TRttiHelperTests.Constructor_KeepsTheOriginalException;
begin
  Assert.WillRaise(
    procedure
    begin
      TRttiHelper.InvokeConstructor(TRttiFailing);
    end,
    EArgumentException);
end;

procedure TRttiHelperTests.ConstructorWithInterface_ReceivesTheInterface;
var
  LService: IRttiService;
  LHolder: TRttiServiceHolder;
begin
  LService := TRttiService.Create;
  LHolder := TRttiHelper.InvokeConstructorWithInterface(TRttiServiceHolder, LService,
    TypeInfo(IRttiService)) as TRttiServiceHolder;
  try
    Assert.IsTrue(Assigned(LHolder.Service), 'service');
    Assert.AreEqual(42, LHolder.Service.Code);
  finally
    LHolder.Free;
  end;
end;

procedure TRttiHelperTests.ConstructorWithInterface_ReceivesTheConnection;
var
  LConnection: IConnection;
  LHolder: TRttiConnectionHolder;
begin
  LConnection := CreateTestConnection;
  LHolder := TRttiHelper.InvokeConstructorWithInterface(TRttiConnectionHolder, LConnection,
    TypeInfo(IConnection)) as TRttiConnectionHolder;
  try
    Assert.IsTrue(LHolder.Connection = LConnection);
  finally
    LHolder.Free;
  end;
end;

procedure TRttiHelperTests.ConstructorWithInterface_NilInterface_IsPassed;
var
  LHolder: TRttiServiceHolder;
begin
  LHolder := TRttiHelper.InvokeConstructorWithInterface(TRttiServiceHolder, nil,
    TypeInfo(IRttiService)) as TRttiServiceHolder;
  try
    Assert.IsFalse(Assigned(LHolder.Service));
  finally
    LHolder.Free;
  end;
end;

procedure TRttiHelperTests.ConstructorWithInterface_NotAccepted_Raises;
var
  LService: IRttiService;
begin
  LService := TRttiService.Create;
  Assert.WillRaise(
    procedure
    begin
      TRttiHelper.InvokeConstructorWithInterface(TRttiSample, LService, TypeInfo(IRttiService));
    end,
    Exception);
end;

procedure TRttiHelperTests.FindConstructor_ComparesTypes;
begin
  Assert.IsTrue(TRttiHelper.HasConstructor(TRttiSample, []), 'no parameter');
  Assert.IsTrue(TRttiHelper.HasConstructor(TRttiSample, [TypeInfo(Integer)]), 'Integer');
  Assert.IsTrue(TRttiHelper.HasConstructor(TRttiSample, [TypeInfo(string), TypeInfo(Integer)]), 'two');
  Assert.IsFalse(TRttiHelper.HasConstructor(TRttiSample, [TypeInfo(Double)]), 'Double');
  Assert.IsFalse(TRttiHelper.HasConstructor(TRttiSample, [TypeInfo(Integer), TypeInfo(string)]), 'order');
  Assert.IsTrue(TRttiHelper.HasConstructor(TRttiServiceHolder, [TypeInfo(IRttiService)]), 'interface');
  Assert.IsFalse(TRttiHelper.HasConstructor(TRttiServiceHolder, [TypeInfo(IRttiOther)]), 'other interface');
end;

procedure TRttiHelperTests.Properties_AreListed;
begin
  Assert.IsTrue(Length(TRttiHelper.GetProperties(TRttiSample)) >= 3);
  Assert.IsTrue(Assigned(TRttiHelper.GetProperty(TRttiSample, 'Text')));
  Assert.IsFalse(Assigned(TRttiHelper.GetProperty(TRttiSample, 'Missing')));
end;

procedure TRttiHelperTests.PropertyValue_ReadsAndWrites;
var
  LSample: TRttiSample;
begin
  LSample := TRttiSample.Create;
  try
    TRttiHelper.SetPropertyValue(LSample, 'Number', 9);
    Assert.AreEqual(9, LSample.Number);
    Assert.AreEqual(9, TRttiHelper.GetPropertyValue(LSample, 'ReadOnlyNumber').AsInteger);
  finally
    LSample.Free;
  end;
end;

procedure TRttiHelperTests.PropertyValue_UnknownName_Raises;
var
  LSample: TRttiSample;
begin
  LSample := TRttiSample.Create;
  try
    Assert.WillRaise(
      procedure
      begin
        TRttiHelper.GetPropertyValue(LSample, 'Missing');
      end,
      Exception, 'read');
    Assert.WillRaise(
      procedure
      begin
        TRttiHelper.SetPropertyValue(LSample, 'Missing', 1);
      end,
      Exception, 'write');
  finally
    LSample.Free;
  end;
end;

procedure TRttiHelperTests.PropertyValue_WrongType_Raises;
var
  LSample: TRttiSample;
begin
  LSample := TRttiSample.Create;
  try
    LSample.Number := 3;
    Assert.WillRaise(
      procedure
      begin
        TRttiHelper.SetPropertyValue(LSample, 'Number', TValue.From<string>('abc'));
      end,
      EInvalidCast);
    Assert.AreEqual(3, LSample.Number);
  finally
    LSample.Free;
  end;
end;

procedure TRttiHelperTests.ImplementsInterface_ChecksTheGuid;
var
  LService: TRttiService;
  LKeepAlive: IRttiService;
begin
  LService := TRttiService.Create;
  LKeepAlive := LService;
  Assert.IsTrue(TRttiHelper.ImplementsInterface(LService, IRttiService));
  Assert.IsFalse(TRttiHelper.ImplementsInterface(LService, IRttiOther));
end;

initialization
  TDUnitX.RegisterTestFixture(TRttiHelperTests);

end.
