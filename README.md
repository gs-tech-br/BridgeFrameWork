# BridgeFrameWork

![Delphi](https://img.shields.io/badge/Delphi-10.4%2B-red)
![FireDAC](https://img.shields.io/badge/FireDAC-Enabled-blue)
![Platform](https://img.shields.io/badge/Platform-Windows%20%7C%20Linux-lightgrey)
![License](https://img.shields.io/badge/License-MIT-green)

**BridgeFrameWork** e um framework backend robusto e flexivel para **Delphi**, desenhado para simplificar o desenvolvimento de aplicacoes empresariais. Ele implementa uma arquitetura **MVC (Model-View-Controller)** limpa, integrada a um **ORM customizado** baseado em **RTTI** e **Atributos**, permitindo persistencia de dados agil e desacoplada.

---

## \\u1F680 Funcionalidades Principais

*   **ORM Inteligente:** Mapeie suas classes Delphi diretamente para tabelas do banco de dados usando Atributos customizados (`[Entity]`, `[Column]`, `[PrimaryKey]`), eliminando SQL repetitivo.
*   **Arquitetura MVC:** Separacao clara de responsabilidades com `Controllers` para regras de negocio e `Models` para persistencia.
*   **Multi-Database:** Suporte a SQL Server, SQLite, MySQL, PostgreSQL, Oracle e Firebird via FireDAC.
*   **Multiplataforma:** Suporte a Windows e Linux com configuracao automatica de drivers.
*   **Injecao de Dependencia:** Interface `IConnectionCredentialsProvider` para credenciais customizadas ou leitura automatica do `.ini`.
*   **Configuracao Flexivel de Drivers:** Interface `IDriverConfigProvider` para customizacao de caminhos de bibliotecas.
*   **Generics Power:** Controllers e Models genericos (`TController<T>`) para operacoes CRUD padronizadas e tipadas.
*   **Validacao Automatica:** Validacoes de campos obrigatorios e tamanhos de string baseadas em metadados antes da persistencia.
*   **Lazy Loading:** Carregamento sob demanda de relacionamentos (`[BelongsTo]`, `[HasMany]`) transparentemente.
*   **Suporte a Transacoes:** Controle transacional simplificado (`Begin`, `Commit`, `Rollback`).
*   **Batch Insert Otimizado:** Metodo `InsertBatch` para insercoes em massa com prepared statements, ate 27x mais rapido que insert individual.
*   **Suporte Assincrono:** Operacoes de banco de dados nao bloqueantes via `TAsyncController` e Connection Pooling.
*   **Query Builder:** Construcao fluente de consultas SQL diretamente no codigo Delphi, com suporte a filtros complexos, ordenacao e paginacao.
*   **REST API Ready:** Base `TRestController` integrada ao **Horse** para criacao rapida de APIs JSON com suporte completo a **GET, POST, PUT, DELETE** e **PATCH** (atualizacoes parciais).

---

## \\u1F3D7 Arquitetura

O framework e organizado em camadas logicas para garantir manutenibilidade e escalabilidade:

### 1. MetaData (ORM Core)
O coracao do framework. Utiliza RTTI para ler atributos das classes (`TEntity`) e gerar comandos SQL dinamicamente.
*   `TMetaDataManager`: Gerenciador de metadados singleton.
*   `Attributes`: Definem o mapeamento (`[Table('CLIENTES')]`, `[Column('ID', True)]`).

### 2. Controller
A porta de entrada para a logica de negocios.
*   `TController`: Classe base que oferece metodos CRUD (`Insert`, `Update`, `UpdatePartial`, `Delete`, `Load`, `Find`).
*   Gerencia o ciclo de vida das transacoes e validacoes de regras de negocio.

### 3. Model
Responsavel pela comunicacao direta com o banco de dados.
*   Abstrai a execucao de SQL e manuseio de `TDataSet`/`TFDQuery`.

### 4. Connection
Gerencia conexoes de banco de dados atraves de um padrao **Factory** com suporte a injecao de dependencia:
*   `IConnectionCredentialsProvider`: Interface para fornecer credenciais de conexao.
*   `IDriverConfigProvider`: Interface para configuracao de drivers (VendorLib, VendorHome).
*   `TConnectionData`: Implementacao padrao que le do arquivo `.ini`.
*   `TConnectionFactory`: Factory inteligente que detecta provider registrado ou usa `.ini`.
*   **Drivers suportados:** SQL Server, SQLite, MySQL, PostgreSQL, Oracle, Firebird.

---

## \\u1F4E6 Instalacao

### Pre-requisitos
*   Delphi 10.4 ou superior (Recomendado).
*   Componentes FireDAC instalados.

### Passos
1.  Clone este repositorio:
    ```bash
    git clone https://gitlab.com/jvictor_gs/bridgeframework.git
    ```
2.  Adicione as pastas `Classes`, `Connection`, `Controller`, `MetaData` e `Model` ao `Library Path` do seu Delphi ou ao `Search Path` do seu projeto.

### Requisitos para Linux
Para uso em Linux, instale as bibliotecas cliente do banco de dados:

```bash
# PostgreSQL
sudo apt install libpq5

# MySQL
sudo apt install libmysqlclient21

# SQLite
sudo apt install libsqlite3-0

# Firebird
sudo apt install libfbclient2

# SQL Server (ODBC)
curl https://packages.microsoft.com/keys/microsoft.asc | sudo apt-key add -
sudo apt install msodbcsql17 unixodbc

# Oracle - Baixe o Oracle Instant Client e configure LD_LIBRARY_PATH
```

---

### Versao minima de cada banco

A tabela mostra o que o SQL gerado pelo framework exige. O driver do FireDAC e a biblioteca cliente podem exigir uma versao mais nova.

| Banco | Versao minima | O que define a versao | Limite e paginacao |
|---|---|---|---|
| SQLite | 3 | - | `LIMIT n` |
| PostgreSQL | 8.2 | `INSERT ... RETURNING` | `LIMIT n` |
| MySQL | 5.0 | `INFORMATION_SCHEMA`, usado nos lotes | `LIMIT n` |
| SQL Server | 2012 | `OFFSET ... FETCH` | `OFFSET 0 ROWS FETCH NEXT n ROWS ONLY` |
| Oracle | 12c (12.1) | `OFFSET ... FETCH` | `OFFSET 0 ROWS FETCH NEXT n ROWS ONLY` |
| Firebird | 2.0, ou 3.0 com colunas `BOOLEAN` | `ROWS` e `INSERT ... RETURNING` | `ROWS 1 TO n` |

Os testes automatizados executam SQL em SQLite. Nos outros bancos o texto do SQL e conferido, mas nao executado; o PostgreSQL tem testes de integracao opcionais (veja [Testes](#testes)).

*   A clausula de cada banco e escrita so em `GetLimitClause` do gerador (`Bridge.Connection.Generator.*`). `GetLimitSQL`, a conexao, o Query Builder e a paginacao por cursor usam a mesma.
*   O SQL Server so aceita `OFFSET ... FETCH` depois de `ORDER BY`. Uma consulta sem ordenacao recebe `ORDER BY (SELECT NULL)`, que nao ordena nada: para saber quais linhas vem primeiro, informe a ordem.
*   Uma classe propria de `IConnection` continua valendo: o Query Builder e, agora tambem, o cursor acrescentam o que `GetLimitClause` dela devolver. Se devolver vazio, o cursor usa `LIMIT n`, como antes. Para reescrever a consulta inteira, implemente tambem `ISelectLimiter`.
*   `GenerateCreateTableScript` escreve so para SQLite.

---

## \\u1F6E0 Como Usar

### 1. Definindo uma Entidade
Decore sua classe com os atributos do framework:

```delphi
type
  [Entity('TB_CLIENTE')]
  TCliente = class
  private
    // IMPORTANTE: Para o motor de Alta Performance (FastRTTI),
    // os campos privados DEVEM seguir o padrao 'F' + NomeDaPropriedade.
    // Ex: property Nome -> field FNome
    [Id(True)] //Define a coluna como chave primaria autoincremento
    [Column('ID', 0, False)] // Nome, Size, Nullable
    FId: Integer;
    
    [Column('NOME', 100, False)]
    FNome: String;
'    
    [BelongsTo('ID_GRUPO')]
    FGrupo: TLazy<TGrupo>;

    [HasMany('ID_CLIENTE')]
    FPedidos: TLazyList<TPedido>;
  public
    property Id: Integer read FId write FId;
    property Nome: String read FNome write FNome;
    property Grupo: TLazy<TGrupo> read FGrupo write FGrupo;
    property Pedidos: TLazyList<TPedido> read FPedidos write FPedidos;
  end;
```

> [!IMPORTANT]
> **Convencao de Nomenclatura Obrigatoria**: O framework utiliza acesso direto a memoria para maxima performance. Para que isso funcione, e **obrigatorio** que cada propriedade persistida tenha um campo privado correspondente com o prefixo 'F'. Ex: `property Endereco` deve ter um campo `FEndereco`. Se nao houver correspondencia, o campo sera ignorado pelo ORM.

#### Tipos de coluna suportados
Um campo com `[Column]` precisa ser `Integer`, `Cardinal`, `Int64`, `Double` (inclusive `TDateTime`, `TDate` e `TTime`), `Currency`, `Boolean`, `string` ou `Variant`. Qualquer outro tipo (`Byte`, `Single`, `AnsiString`, enumeracoes...) gera excecao ao montar os metadados, em vez de ser ignorado ou gravado com o tamanho errado.

#### Chave estrangeira anulavel: `[NullIfZero]`
Para uma FK que aceita NULL, use `Integer` (ou `Int64`) com `[NullIfZero]`: o ORM grava 0 como NULL, le NULL como 0, e o JSON mostra o zero como `null` (e aceita `null` como zero).

```delphi
    [Column('ID_GRUPO', 0, True)]
    [NullIfZero]
    FIdGrupo: Integer;
```

Reserve `Variant` para valores em que o zero e valido e diferente de NULL, como um custo desconhecido.

#### Entidade sem `[Id]`
`Update`, `UpdatePartial` (PATCH), `Delete`, soft delete, `Restore` e os metodos em lote exigem `[Id]` e levantam `EBridgeConnectionError` sem ele, mesmo que a classe tenha `[CompositeKey]`. Antes, com `[CompositeKey]` e sem `[Id]`, UPDATE e DELETE filtravam so pela empresa e atingiam todas as linhas dela. A leitura e o `InsertBatch` nao precisam de `[Id]`; o `Insert` individual continua exigindo.

#### Subclasse de entidade
Uma subclasse sem `[Entity]` proprio segue as regras de JSON da classe pai, inclusive em listas e relacionamentos: `[JsonIgnore]`, `[Ignore]` e `[ProtectedField]` herdados valem, e o JSON tem so as colunas mapeadas e os relacionamentos. Antes ela era tratada como classe comum e todos os campos apareciam. Se a subclasse declarar a propriedade de novo, a protecao do pai continua; para muda-la, ponha outro `[JsonIgnore]` ou `[ProtectedField]` na nova declaracao. O nome da tabela nao e herdado: para gravar ou ler a subclasse no banco, repita o `[Entity]`.

### 2. Usando o Controller
Utilize o `TController` para manipular seus dados:

```delphi
var
  LController: TController;
  LCliente: TCliente;
begin
  LController := TController.Create;
  LCliente := TCliente.Create;
  try
    // Inserir
    LCliente.Nome := 'Joao Silva';
    LController.Insert(LCliente);
    
    // Buscar
    if LController.Load(LCliente, 1) then
      ShowMessage('Cliente encontrado: ' + LCliente.Nome);
      
  finally
    LCliente.Free;
    LController.Free;
  finally
    LCliente.Free;
    LController.Free;
  end;
end;
```

#### Criterio `IN`
Cada valor do `IN` vira um parametro do SQL. Prefira um array:

```delphi
LCriteria.Add(TCriterion.Create('ID', coIN, VarArrayOf([1, 2, 3])));
LCriteria.Add(TCriterion.Create('NOME', coIN, VarArrayOf(['Silva, Joao', 'Maria'])));
```

| Valor | Resultado |
|---|---|
| Array `Variant` | Um parametro por item, sem dividir nem tirar aspas do texto |
| Valor unico que nao e texto | Um parametro |
| Texto, como `1, 2` ou `'a, b', 'O''Brien'` | Dividido nas virgulas fora das aspas simples. Sem aspas, os espacos em volta saem; dentro delas, virgulas e espacos ficam, e `''` vale uma aspa |
| Item em branco no texto, ou nulo no array | Ignorado. O texto vazio e `''` entre aspas, ou `''` no array |
| Nenhum valor | A condicao vira `1 = 0`: nenhuma linha |
| Aspa sem fechar, ou valor que nao cabe no tipo da coluna | `EBridgeConnectionError` |

No Query Builder e na paginacao por cursor, o texto e convertido para o tipo da coluna mapeada (datas em ISO 8601). `Find`, `FindAll` e `LoadAll` nao conhecem os tipos: um numero sem aspas vai como numero, e o resto vai como texto. Neles, para datas, passe `TDateTime` em um array.

**Mudanca de comportamento:** o texto do `IN` nao e mais SQL. Subconsultas, funcoes e nomes de coluna dentro dele viram valores; para isso, escreva a consulta com `CreateDataSet`. O limite de parametros do banco passa a valer para a lista (por exemplo, 2100 no SQL Server).

Os nomes de coluna e o operador do criterio continuam indo direto para o SQL: nunca os receba do usuario sem validar com `TryFindProperty`.

### 3. Mapeamento Hibrido (SQL Customizado + ORM)
Para cenarios complexos onde voce precisa de SQL puro, mas quer trabalhar com objetos:

```delphi
// No Model (encapsulando a query complexa)
function TClienteModel.BuscarInativosComPendencia: TFDQuery;
begin
  Result := Self.FConnection.CreateQuery;
  Result.SQL.Text := 'SELECT * FROM TB_CLIENTE c JOIN ... WHERE ...';
  Result.Open;
end;

// No Controller/View (consumindo)
var
  LLista: TObjectList<TCliente>;
  LQuery: TFDQuery;
  LController: IController;
begin
  LLista := TObjectList<TCliente>.Create;
  LController := TControllerRegistry.Instance.Get<TCliente>;
  LQuery := (LController as TBaseController).Model.FindAll('TB_CLIENTES', nil); // Exemplo simplificado
  try
    // Mapeia o DataSet resultante para a Lista de Objetos
    // Nota: Como interfaces Delphi nao suportam metodos genericos, 
    // precisamos fazer cast para TBaseController ou TController<T>
    (LController as TBaseController).LoadFromDataSet<TCliente>(LLista, LQuery);
    
    // Use seus objetos normalmente
  finally
    LLista.Free;
    LQuery.Free;
  end;
end;
```

### 4. Operacoes Assincronas (Novo)
Para nao travar a interface do usuario durante operacoes pesadas, utilize o `TAsyncController`:

```delphi
uses Bridge.Async.Controller;

// ...
  LController.LoadAllAsync<TCliente>(
    nil, // params
    procedure(AList: TObjectList<TCliente>)
    begin
      // Sucesso: executado na Thread Principal
      ShowMessage('Carregados ' + AList.Count.ToString + ' clientes');
      // A lista agora pertence a voce, nao esqueca de liberar!
      AList.Free;
    end,
    procedure(AMessage: string)
    begin
      // Erro: executado na Thread Principal
      ShowMessage('Erro: ' + AMessage);
    end
  );
```

### 5. Batch Insert para Alto Desempenho
Para insercoes em massa, utilize o `InsertBatch` com transacao para maxima performance (~27x mais rapido):

```delphi
var
  LController: TBaseController;
  LClientes: TObjectList<TCliente>;
  I: Integer;
begin
  LController := TBaseController.Create(FConnection);
  LClientes := TObjectList<TCliente>.Create(True);
  try
    // Prepara a lista de objetos
    for I := 1 to 1000 do
    begin
      var LCliente := TCliente.Create;
      LCliente.Nome := 'Cliente ' + I.ToString;
      LClientes.Add(LCliente);
    end;
    
    // Insere em batch (prepared statement otimizado)
    LController.BeginTransaction;
    try
      LController.InsertBatch<TCliente>(LClientes);
      LController.CommitTransaction;
    except
      LController.RollbackTransaction;
      raise;
    end;
  finally
    LClientes.Free;
    LController.Free;
  end;
end;
```

> [!TIP]
> O `InsertBatch` usa prepared statements para executar o SQL apenas uma vez e fazer bind de parametros a cada iteracao.

> [!WARNING]
> Os lotes so sao atomicos dentro de uma transacao. Sem ela, uma falha no meio mantem as linhas anteriores gravadas. Os lotes, o PATCH e o `Restore` nao geram auditoria.

---

## \\u1F4DA Documentacao

A documentacao completa do framework (incluindo guias e referencia de API) pode ser gerada localmente:

1.  Execute o script `build_docs.bat` na raiz do projeto.
2.  Abra o arquivo `site/index.html` no seu navegador.

---

## \\u1F4C2 Estrutura de Diretorios

*   `/Classes` - Classes utilitarias e helpers (ex: Listas Genericas).
*   `/Connection` - Factories e classes de conexao com banco de dados.
*   `/Controller` - Logica de negocio e orquestracao.
*   `/MetaData` - Atributos de mapeamento e gerenciador de RTTI.
*   `/Model` - Implementacao de acesso a dados (DAO).

### 5. Criando APIs REST (Novo)
Crie endpoints poderosos herdando de `TRestController` (requer **Horse**):

```delphi
uses Bridge.Rest.Controller;

type
  // O Controller herda de TRestController<TEntity, TModel>
  // Automaticamente ganha: GET, POST, PUT, PATCH, DELETE com suporte a JSON
  TCategoriaController = class(TRestController<TCategoria, TCategoriaModel>)
  protected
     // Validar insercao
     function allowsInsert(Sender: TObject): TValidate; override;
  end;

// No seu servidor Horse (dpr):
begin
  // Registra as rotas padrao: /categorias, /categorias/paged, /categorias/:id
  TCategoriaController.Create.RegisterRoutes(Horse, 'categorias');
  Horse.Listen(9000);
end;
```

**Regra do id no PUT:** o registro alterado e sempre o da URL (`PUT /categorias/:id`).

| Situacao | Resposta |
|---|---|
| Id do corpo igual ao da URL | 200, altera o registro da URL |
| Id do corpo diferente do da URL | 400, nada e alterado |
| Id ausente ou nulo no corpo | 200, vale o id da URL |
| Registro inexistente | 404 |

O PUT grava o registro inteiro: campos omitidos no corpo ficam vazios ou zerados. Para alterar so alguns campos, use PATCH, que nao aceita o id no corpo.

**Nulos no JSON de saida:** uma coluna `[NullIfZero]` com zero aparece como `null`; uma propriedade `Variant` nula fica fora do objeto.

**Soft delete sem valor de restauracao:** com `[SoftDelete(1)]`, `Restore` devolve o campo numerico ou booleano a zero. Para outro valor, informe-o: `[SoftDelete(1, 5)]`.

**Filtros no GET:** em `GET /categorias` e `GET /categorias/paged`, cada parametro da URL (exceto `page_size`, `cursor`, `order_by` e `order_desc`) e um filtro. O nome pode ser o da propriedade ou o da coluna, sem diferenciar maiusculas de minusculas.

| Situacao | Resposta |
|---|---|
| Propriedade mapeada na entidade | 200, lista filtrada |
| Nome que nao esta mapeado, mesmo que a coluna exista na tabela | 400 |
| Propriedade que `[JsonIgnore]` tira da resposta | 400 |
| Campo com `[ProtectedField]` sem o privilegio | 403 |

Um campo com `[JsonIgnore(False, True)]` aparece na resposta, entao continua valendo como filtro e como ordenacao.

Ao sobrescrever `GetAll`, use `AddQueryFilters` para montar os filtros. Nunca passe um nome vindo da requisicao para `ResolveColumnName`: ele devolve nomes desconhecidos sem alteracao, e o resultado vai direto para o SQL.

**Erros:** a mensagem interna de uma excecao nunca vai para o cliente.

| Situacao | Resposta |
|---|---|
| Validacao da entidade, `allowsInsert`, `allowsUpdate` ou `allowsDelete` recusou | 400 com a mensagem |
| `Exception` levantada por um hook, como `BeforeInsert` ou `SetDefaultFields` | 400 com a mensagem |
| PATCH sem campos, com campo inexistente ou com campo de chave | 400 com a mensagem |
| Erro do banco, de transacao ou do framework durante a gravacao | 400 com `The operation could not be completed` |
| `EHorseException` dentro de `SafeExecute` | status e texto da excecao |
| Qualquer outra excecao, inclusive falha ao abrir a conexao | 500 com `Internal Server Error` |

O detalhe dos erros internos vai para o log: registre um `ILogProvider` com `TLogManager.GetInstance.SetLogProvider`. Sem um provider habilitado, um aplicativo de console escreve o detalhe em `stderr`; nos demais ele se perde. Como o texto de uma `Exception` comum levantada em um hook chega ao cliente, nao coloque detalhes internos nela. Para mudar essa regra, sobrescreva `FailureMessage`.

### 6. Paginacao por Cursor Nativamente no Banco (Novo)

O framework agora expoe nativamente o mecanismo de **Keyset Pagination** por meio de um middleware para Horse. Isso significa que apenas os registros estritamente necessarios sao consultados no banco de dados, com a clausula de limite de cada banco, sem trafegar tabelas inteiras para a memoria.

Ao usar `TRestController.RegisterRoutes`, a rota paginada `/paged` e injetada automaticamente.

**Como consumir a API:**
1. Primeira pagina: chamada GET padrao definindo o tamanho da pagina.
   `GET /categorias/paged?page_size=5`
2. Proxima pagina: repasse o token retornado na propriedade `next_cursor`.
   `GET /categorias/paged?page_size=5&cursor=<TOKEN_BASE64>`

Opcionalmente e possivel alterar a ordenacao via `order_by=NOME_PROPRIEDADE` e `order_desc=true`. O nome da coluna tambem e aceito.

**Regras dos parametros** (valem para `/categorias` e `/categorias/paged`):

| Situacao | Resposta |
|---|---|
| `page_size` ausente, nao numerico, zero ou negativo | 200, usa 20 |
| `page_size` acima do maximo | 200, usa o maximo |
| `order_by` nao mapeado ou retirado da resposta por `[JsonIgnore]` | 400 |
| `order_by` com `[ProtectedField]` sem o privilegio | 403 |
| `cursor` malformado, sem os campos da ordenacao ou da chave, ou com valor de outro tipo | 400 |

O maximo padrao e 1000. Para mudar, atribua `THorseCursorPagination.MaxPageSize` uma vez, ao iniciar o servidor. A resposta de `/paged` informa em `page_size` o tamanho usado.

O cursor vale para a ordenacao em que foi gerado: ao mudar `order_by`, recomece da primeira pagina. Campos a mais no cursor sao ignorados e nao chegam ao SQL.

Ao sobrescrever `GetAll`, leia os parametros com `ReadPagination` e o cursor com `THorseCursorPagination.TryDecodeCursor`. `DecodeCursor` continua disponivel, mas trata um cursor invalido como primeira pagina.

**Envelope de Resposta JSON:**
```json
{
  "data": [
    { "Id": 11, "Descricao": "Aco Inox" },
    { "Id": 12, "Descricao": "Aluminio" }
  ],
  "pagination": {
    "page_size": 5,
    "next_cursor": "eyJJZCI6MTJ9",
    "has_more": true
  }
}
```

---

## Testes

O projeto `Tests/UnitTests/BridgeFramework.Tests.dproj` reune os testes DUnitX. As units abaixo cobrem o nucleo sem rede e sem consultar um banco:

| Unit | O que verifica |
|---|---|
| `Bridge.Tests.MetaData` | Atributos, chaves, busca por propriedade e coluna, cache, soft delete e `EBridgeMetaDataError` |
| `Bridge.Tests.SqlGenerator` | Texto e parametros de INSERT, UPDATE, PATCH, DELETE, criterios e cursor |
| `Bridge.Tests.Validation` | Campos obrigatorios, tamanhos e faixas |
| `Bridge.Tests.RttiHelper` | Construtores, propriedades e interfaces por RTTI |
| `Bridge.Tests.Json` | Tipos, nulos, `[JsonIgnore]`, `[ProtectedField]`, subclasses de entidade e relacionamentos |
| `Bridge.Tests.ColumnTypes` | Tipos de coluna, `Variant` e `[NullIfZero]` |
| `Bridge.Tests.Dialects` | O SQL de cada um dos seis bancos, comparado como texto pelos conectores reais, sem servidor, e o driver que cada conector carrega |

As units `Bridge.Tests.Rest*` testam a API por HTTP, com SQLite em memoria. `Bridge.Tests.SafeSql` executa o criterio `IN` e as gravacoes sem `[Id]` em SQLite, sem rede.

As units abaixo executam SQL em SQLite, em memoria ou em arquivo temporario, sem rede:

| Unit | O que verifica |
|---|---|
| `Bridge.Tests.Persistence` | CRUD, tipos de coluna, nulos, acentos, consultas, paginacao, soft delete e `Restore` |
| `Bridge.Tests.Transactions` | Lotes, commit, rollback, falha no meio e conexao depois do erro |
| `Bridge.Tests.Audit` | `[Audit]` em insert, update e delete, e o rollback junto com a operacao |
| `Bridge.Tests.CompositeKey` | Isolamento entre empresas com `[CompositeKey]` |
| `Bridge.Tests.Relations` | `TLazy`, `[BelongsTo]`, `[HasMany]` e registro de controllers |
| `Bridge.Tests.ResponseProtection` | Cache de privilegios, acesso aos campos, cursor e o resolvedor que le as tabelas `BRIDGE_*` |
| `Bridge.Tests.Pool` | Pool, fabrica, conexao unica e o tempo de vida da conexao, com varias threads |
| `Bridge.Tests.Async` | Resultado, erro, thread de cada callback e liberacao de objetos e do controller no `TAsyncController` |
| `Bridge.Tests.Concurrency` | Metadados, registro, RTTI, JSON, privilegios e log usados por varias threads, e crescimento de memoria, inclusive em falhas |

#### PostgreSQL real (opcional)

Estes testes sao os unicos que precisam de um servidor. Foram executados em um PostgreSQL 17, com a `libpq.dll` 10 de 32 bits.

`Bridge.Tests.Postgres` executa CRUD, tipos, filtros, `IN`, lotes, paginacao, transacoes e conexoes em varias threads em um servidor PostgreSQL. Sem as variaveis abaixo, um teste ignorado avisa que ele nao rodou, e o resto da suite nao muda.

| Variavel | Conteudo |
|---|---|
| `BRIDGE_TEST_PG_SERVER` | Servidor |
| `BRIDGE_TEST_PG_DATABASE` | Banco. O nome precisa ter a palavra `test` ou `teste`, como em `app_test`; outro nome e recusado antes de conectar |
| `BRIDGE_TEST_PG_USER` | Usuario com permissao de criar esquemas no banco |
| `BRIDGE_TEST_PG_PASSWORD` | Senha, se houver. Nunca a grave em arquivo |
| `BRIDGE_TEST_PG_PORT` | Porta, 5432 se omitida |
| `BRIDGE_TEST_PG_VENDORLIB` | Caminho da `libpq.dll`, se nao estiver no `PATH`. O projeto de testes e Win32 e precisa da versao de 32 bits |

Cada execucao cria um esquema `bridge_test_<id>`, trabalha so nele e o apaga no fim. Se o processo for interrompido no meio, o esquema fica e pode ser apagado a mao.

Os testes marcados com `[Ignore]` descrevem defeitos conhecidos cuja correcao muda o comportamento publico. O motivo esta no proprio atributo. As units de concorrencia usam eventos com limite de tempo: um deadlock reprova o teste em vez de travar a suite. O callback de uma operacao assincrona roda antes de a tarefa devolver a conexao: o teste espera todas as devolucoes antes de terminar.

### Correcoes na persistencia

*   `[Audit]`: `Update` e `Delete` funcionam com `[Id]` de texto e com entidades que tem relacionamentos. O valor antigo vem da linha da propria empresa (`[CompositeKey]`), e o `Delete` nao chama mais `GetCustomId`.
*   `TLazy` e `TLazyList`: o objeto e a lista carregados passam pelo proprio construtor, `[BelongsTo]` aceita chave de texto e `SetLoader` libera a lista anterior.
*   `UpdateBatch` e `DeleteBatch` filtram tambem pelo `[CompositeKey]`, como `Update` e `Delete`. Antes atingiam linhas de outra empresa com o mesmo `[Id]`, e o `UpdateBatch` trocava a empresa da linha.
*   `Count` conta todas as linhas, e nao so as 50 primeiras.
*   Filtros de texto sao enviados como Unicode.
*   `LoadPaged` e `ExistsFieldValue` nao deixam mais objetos na memoria.
*   Criar um `TController<T>` com uma conexao nao abre mais a conexao padrao.
*   `Commit` e `Rollback` nao escrevem mais no console.

### Correcoes por banco

*   SQL Server, Oracle e Firebird: `Limit` do Query Builder, a paginacao por cursor e as rotas `/paged` geravam `LIMIT`, que eles nao aceitam. O SQL de SQLite, PostgreSQL e MySQL nao mudou.
*   SQL Server: a tabela com esquema, como `[Entity('VENDAS.PEDIDO')]`, vira `[VENDAS].[PEDIDO]` nas gravacoes, e nao mais `[VENDAS.PEDIDO]`.
*   Oracle e Firebird: os lotes encontram as colunas de uma tabela cujo nome esta em minusculas no `[Entity]`.
*   Firebird: o conector usa o driver `FB` do FireDAC. Antes incluia so o do InterBase, e a conexao falhava com `Driver [FB] is not registered`.
*   A paginacao por cursor aceita criterios com grupos (`ctOpenGroup` e `ctCloseGroup`).
*   Lotes, paginacao por cursor e Query Builder enviam texto como Unicode, como as gravacoes individuais. Antes, um caractere fora da pagina de codigo do Windows virava `?`.
*   PostgreSQL: `Currency` e enviado como `NUMERIC`, e nao mais como `MONEY`. Antes, o filtro e a paginacao por uma coluna `NUMERIC` falhavam, e a gravacao guardava so duas casas decimais.
*   PostgreSQL: um criterio com texto sobre uma coluna de outro tipo (Boolean, data ou valor) e recusado pelo servidor, exceto no `IN`. Informe o valor no tipo da coluna.
*   A paginacao por cursor compara `TDateTime` como data. Antes ia como numero: o PostgreSQL recusava, e o SQLite repetia ou pulava paginas.
*   Os lotes nao aceitam tabela com esquema no nome em nenhum banco.

### Conexoes e concorrencia

*   **A conexao e liberada com a ultima referencia.** Antes ficava na memoria, e aberta no servidor, ate o fim do programa. Quem guarda um `TFDQuery` ou o `TFDConnection` de `getConnection` precisa guardar tambem o `IConnection`: sem ele, a consulta e fechada.
*   **Uma transacao aberta e desfeita quando a conexao fecha.** Antes era gravada. Quem dependia disso precisa chamar `Commit`.
*   `MaxConnections` limita so as conexoes ociosas do pool. Nao ha limite de conexoes em uso, espera nem tempo esgotado: sem conexao ociosa, o pool abre outra.
*   O pool abre conexoes fora do lock, e uma conexao devolvida duas vezes seguidas entra so uma vez. Nao use a conexao depois de devolve-la.
*   Uma tentativa de conexao recusada nao deixa mais objetos na memoria.
*   A primeira carga dos metadados de uma classe por varias threads nao gera mais erro de chave duplicada, e `ClearCache` nao invalida os metadados em uso.
*   `TConnectionSingleton`, `TLogManager` e a configuracao padrao do `TBridgeNeon` sao criados uma unica vez, mesmo com varias threads. A conexao do singleton continua sendo de uma thread por vez.
*   Privilegios lidos antes de `InvalidateSubject`, `ClearCache` ou `SetPrivilegeResolver` nao voltam mais para o cache depois da chamada.
*   `TAsyncController`: o controller pode ser liberado antes de a tarefa comecar, e a entidade de `FindAsync` pertence ao callback mesmo que ele gere uma excecao. `LoadAllAsync` entrega os dois callbacks na thread principal; `SaveAsync`, so o de erro; `DeleteAsync`, `RestoreAsync` e `FindAsync` chamam ambos na thread da tarefa. Nao ha cancelamento.
*   O `ILogProvider` e chamado por varias threads ao mesmo tempo e precisa suportar isso.

---

## \\u1F91D Contribuicao

Contribuicoes sao bem-vindas!
1.  Faca um **Fork** do projeto.
2.  Execute `install_hooks.bat` para configurar os hooks de git (opcional, mas recomendado).
3.  Crie uma **Feature Branch** (`git checkout -b feature/MinhaFeature`).
4.  Faca o **Commit** (`git commit -m 'Adiciona MinhaFeature'`).
5.  Faca o **Push** (`git push origin feature/MinhaFeature`).
6.  Abra um **Merge Request**.

---

## \\u1F4C4 Licenca

Distribuido sob a licenca **MIT**. Veja `LICENSE` para mais informacoes.
