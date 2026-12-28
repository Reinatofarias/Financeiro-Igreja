# Financeiro da Igreja

Sistema financeiro da igreja: contas (Mercado Pago, Cora, PagBank, caixa físico), lançamentos com partidas dobradas, fundos vinculados, caixa físico com conferência, painel e relatórios para impressão.

Stack: Next.js 16 (App Router) + TypeScript, Supabase (Postgres, Auth, Storage) e Vercel.

O desenho completo (arquitetura, matriz de integrações, modelo de dados e fases) está em [docs/ARQUITETURA.md](docs/ARQUITETURA.md). A definição de cada número do painel está em [docs/INDICADORES.md](docs/INDICADORES.md).

## Dois apps neste repositório

| Pasta | O que é | Projeto na Vercel |
| --- | --- | --- |
| raiz | Proclamai360: a gestão da igreja em `/360` e o financeiro em `/financeiro`, com o mesmo login | `profinance` |
| [`site/`](site/README.md) | Site institucional da Comunidade Proclamai, com a apresentação do Proclamai360 em `/360` | `comunidadeproclamai` (Root Directory: `site`) |

O site encaminha `/360/...`, `/financeiro` e `/360-static` (JS e CSS do sistema, ver `assetPrefix`) para o projeto do sistema, então banco, senhas e a tarefa diária ficam só nele. Os endereços antigos (`/login`, `/lancamentos`...) redirecionam em `next.config.ts`. Imagens do sistema ficam em `public/360/`, que também passa pelo site.

## Proclamai360 (etapa 1)

- **Níveis**: o administrador é o mesmo do financeiro (`memberships`). Líder de setor, líder de arca e supervisor de arcas ficam em `access_grants` e **não** entram em `memberships`, por isso não enxergam nada do financeiro. A mesma pessoa pode ter vários acessos.
- **Usuários** (`/360/usuarios`): o administrador cria qualquer nível; a senha provisória aparece uma vez, com a mensagem pronta para o WhatsApp.
- **Lembretes no celular**: todo dia às 9h (12h UTC) a Vercel chama `/360/api/cron/lembretes`, protegida por `CRON_SECRET`. O líder da arca que ativou os lembretes recebe um aviso no dia do encontro e outro no dia seguinte. As chaves dos avisos nascem no primeiro uso e ficam em `push_keys`, que só o servidor lê. O texto leva só quantidades, nunca nomes nem pedidos.
- **Visitantes**: o QR code abre `comunidadeproclamai.com.br/visitante` (redireciona para `/360/cadastro`, sem login). Quem entra como visitante, pelo QR code ou por uma arca, segue a trilha boas-vindas, conversa e arca, com prazo e responsável. Administradores e líderes da Consolidação veem todos e escolhem quem cuida; os outros líderes veem só os seus. As regras estão em `supabase/tests/97_visitantes.sql`.
- **Pedidos de oração**: ficam na página da arca, só para quem cuida dela e para os administradores. O texto não vai para a auditoria.
- **Pessoas, setores e arcas**: cada líder vê e organiza só quem é do grupo dele. Quem garante é o RLS (`supabase/tests/70_proclamai360.sql`).
- Quem é só do financeiro entra direto em `/financeiro`.
- Precisa da migração `20261227001200_proclamai360_base.sql`. Sem ela, o financeiro funciona e a gestão mostra um aviso.

## O que já funciona (Fases 1 a 4)

- Login com e-mail e senha, recuperação de senha, verificação em duas etapas (TOTP, opcional em Minha conta, obrigatória para o administrador).
- Perfis: administrador, tesoureiro, operador financeiro, aprovador, conselho fiscal/auditor e liderança. Convites por e-mail.
- Contas financeiras com saldo inicial, categorias (com subcategorias), fundos, ministérios, projetos, centros de custo, formas de pagamento, fornecedores e doadores (dados restritos).
- Receitas (com tarifa), despesas com rateio, transferências entre contas (com opção "em trânsito"), estorno em vez de edição, comprovantes privados.
- Caixa físico: abertura, fechamento com contagem por cédulas e moedas, diferença lançada como sobra ou falta, conferência por uma segunda pessoa.
- Fechamento de mês (nada entra num mês fechado sem reabertura justificada).
- Painel com filtros, relatório mensal para impressão (A4 retrato, A4 paisagem, A3 e tela) e exportação CSV.
- Auditoria de todas as alterações (sem CPF, Pix ou telefone de doadores no histórico).

## Conciliação (Fase 2)

Em **Conciliação**, importe o extrato e resolva cada movimento:

- **Mercado Pago**: Seu negócio › Relatórios › **Extrato da conta** (CSV). Este é o recomendado, porque traz saldo inicial e final do período e mostra se o saldo do sistema bate com o do banco. O relatório de **liberações** também é aceito.
- **Outros bancos** (Cora, PagBank e outros): extrato em **OFX** ou **CSV**. No CSV, o sistema reconhece as colunas de data, descrição e valor pelo título. Use sempre o mesmo formato para a mesma conta.
- Importar o mesmo período de novo não duplica nada: o extrato e o relatório de liberações usam a mesma identificação do pagamento.
- Importou o arquivo errado ou na conta errada? Em **Últimas importações**, clique em **Desfazer**. Só funciona enquanto nenhum movimento daquele arquivo foi lançado, casado ou ignorado; fica registrado na auditoria.

Cada movimento pendente pode ser:

- **Lançado**: marque vários (ex.: todos os Pix recebidos de domingo) e lance com uma categoria. Entradas com tarifa entram pelo valor bruto, com a tarifa separada.
- **Casado** com um lançamento que já existe (o sistema sugere os de mesmo valor, até 5 dias de diferença).
- **Ignorado** com motivo, para movimentos anteriores ao saldo inicial da conta ou que não são da igreja.

O extrato traz o nome de quem fez o Pix, então só administrador, tesoureiro, operador e auditor (com verificação em duas etapas) veem esta tela. O valor importado não pode ser alterado depois; para desfazer um lançamento criado do extrato, estorne o lançamento e o movimento volta a ficar pendente.

## Integração com o Mercado Pago (Fase 3)

Uma vez por dia (7h de Recife) o sistema pede ao Mercado Pago o relatório "Dinheiro em conta" de cada conta integrada e coloca os movimentos novos na **Conciliação**, como pendentes. Nada é lançado sem alguém do financeiro conferir. O mesmo pagamento importado por arquivo e pela integração não duplica.

Para ligar:

1. Em [mercadopago.com.br/developers](https://www.mercadopago.com.br/developers), entre com a conta da igreja > **Suas integrações** > **Criar aplicação** (escolha **QR Code**).
2. Na aplicação, abra **Credenciais de produção** e copie o **Access Token** (`APP_USR-...`).
3. Na Vercel, crie `MERCADOPAGO_ACCESS_TOKEN_1` com o token (a segunda conta usa `_2`) e `CRON_SECRET` com uma senha longa. Faça um redeploy.
4. No sistema, abra a conta em **Contas e saldos** e, em **Integração com o Mercado Pago**, escolha o número do token e salve.
5. Em **Conciliação**, clique em **Sincronizar agora** para a primeira sincronização.

O token dá acesso total à conta do Mercado Pago: fica só na Vercel, nunca no banco, no chat ou em prints. Movimentos anteriores à data do saldo inicial da conta não são importados.

## Contas a pagar, orçamento e fechamento (Fase 4)

- **Contas a pagar e receber**: cadastre energia, água, aluguel, prebenda e o que mais tiver vencimento, inclusive repetindo todo mês (até 36 meses). A conta é só uma previsão: ao **Registrar pagamento**, o sistema cria a despesa (ou receita) com a competência e o vencimento da conta. Estornar esse lançamento devolve a conta para "em aberto".
- **Aprovação**: em **Configurações › Aprovação de despesas**, escolha se contas a pagar precisam de aprovação (todas ou a partir de um valor). Aprovam administrador, tesoureiro e aprovador; quem cadastrou a conta não aprova a própria. Recusa exige motivo e mudar o valor pede nova aprovação.
- **Orçamento**: valor por mês para cada categoria principal (as subcategorias somam nela) e a tela de orçado x realizado, por mês ou acumulado no ano, em regime de competência.
- **Fechamento**: para cada mês, a tela mostra o que falta conferir (caixa aberto, extrato sem conciliar, contas do mês em aberto, despesas aguardando aprovação e transferências em trânsito) e os saldos no último dia. Fechar bloqueia lançamentos no mês; reabrir exige justificativa, que fica na auditoria.

## No celular (como app)

No iPhone, abra o sistema no Safari, toque em **Compartilhar → Adicionar à Tela de Início**. O ícone do Proclamai360 aparece na tela inicial e o sistema abre em tela cheia, com a barra de telas embaixo. No Android, o Chrome oferece **Instalar app**.

## Cadastrar pessoas

Em **Configurações > Pessoas com acesso > Cadastrar pessoa**, o administrador informa nome, e-mail e perfil. O sistema cria o login já confirmado, com uma senha provisória que aparece uma única vez na tela, e libera o acesso na igreja. No primeiro acesso a pessoa cria a própria senha. Não é preciso criar usuários no painel do Supabase.

Se a pessoa já tiver login (por exemplo, criada antes no Supabase), o cadastro só libera o acesso: ela sai e entra de novo com a senha que já usa. O sistema é de uma igreja só: quem entra sem acesso liberado vê "Acesso ainda não liberado", e não a tela de cadastrar igreja.

## Velocidade

- As funções da Vercel rodam em São Paulo (`gru1`, em `vercel.json`), perto do banco. Se o projeto do Supabase estiver em outra região, troque por a mais próxima dela.
- Cada tela confere a sessão uma vez e busca vínculo e perfil em paralelo; ao trocar de tela, o esqueleto aparece na hora enquanto os dados chegam.

## O que ainda NÃO existe

- Integração automática da Cora e do PagBank (por enquanto, extrato em OFX ou CSV).
- Exportação em XLSX e pacote para o contador.
- Prestação de contas pública (Fase 5).

## Instalação (Supabase + Vercel, plano gratuito)

### 1. Banco de dados

1. Crie um projeto no Supabase.
2. Abra **SQL Editor**, cole o conteúdo de [`supabase/instalar.sql`](supabase/instalar.sql) e clique em **Run**. Ele cria tudo de uma vez (é a junção das migrações de `supabase/migrations/`, na ordem).
3. Em **Authentication > Sign In / Providers**, desative **Allow new users to sign up**. As pessoas entram só por convite.
4. Em **Authentication > Multi-Factor**, deixe **TOTP** ativado.
5. Em **Authentication > URL Configuration**:
   - Site URL: o endereço do site da igreja com `/360` no fim (hoje, `https://comunidadeproclamai.com.br/360`).
   - Redirect URLs: o endereço do site e o do sistema, os dois terminando em `/**` (hoje, `https://comunidadeproclamai.com.br/**` e `https://proclamaifinance.vercel.app/**`).
6. Em **Authentication > Emails**, troque os modelos:
   - **Invite user**: assunto "Convite para o financeiro da igreja", corpo de [`supabase/templates/convite.html`](supabase/templates/convite.html).
   - **Reset password**: assunto `{{ if .Data.must_change_password }}Seu acesso ao Proclamai360{{ else }}Criar nova senha no Proclamai360{{ end }}`, corpo de [`supabase/templates/recuperar-senha.html`](supabase/templates/recuperar-senha.html). É o mesmo modelo para o usuário novo e para quem esqueceu a senha.

   Os dois apontam para `/auth/confirm`, que é o caminho que o sistema usa para validar o link.
7. Em **Authentication > Emails > SMTP Settings**, ligue o SMTP do Resend (servidor `smtp.resend.com`, porta `465`, usuário `resend`, senha: uma chave de API do Resend só com permissão de envio). Sem isso o Supabase só entrega e-mail à equipe do projeto.
8. Em **Authentication > Sign In / Providers > Email**, deixe a validade do link (Email OTP Expiration) em `86400` segundos, as 24 horas que o e-mail promete.

### 2. Vercel

1. Importe o repositório na Vercel.
2. Em **Settings > Environment Variables**, crie as variáveis de [`.env.example`](.env.example). Os valores ficam em **Supabase > Project Settings > API**.
   - `SUPABASE_SERVICE_ROLE_KEY` é secreta: nunca com prefixo `NEXT_PUBLIC_`, nunca em chat, print ou planilha.
3. Faça o deploy.

### Atualizar um banco já instalado

Cada fase nova traz um arquivo em `supabase/migrations/`. Rode no **SQL Editor** só os arquivos novos, na ordem (a Fase 2 é `20261026000700_conciliacao.sql` e `20261026000800_desfazer_importacao.sql`; a integração com o Mercado Pago é `20261026000900_integracao_mercado_pago.sql`; o Proclamai360 é `20261227001200_proclamai360_base.sql`, as escalas são `20261228001300_proclamai360_escalas.sql` as arcas, `20261228001600_proclamai360_arcas.sql`, os lembretes e pedidos de oração, `20261228001700_proclamai360_lembretes_e_oracao.sql`, e a jornada do visitante, `20261228001800_proclamai360_visitantes.sql`, seguida de `20261228001900_setor_libertai.sql`). Para instalar do zero, `supabase/instalar.sql` já tem tudo.

### 3. Primeiro acesso

1. No Supabase, **Authentication > Users > Add user > Send invitation** com o e-mail da pastora.
2. Ela abre o e-mail, cria a senha, cadastra a igreja e ativa a verificação em duas etapas. Quem cadastra a igreja vira administrador.
3. Os demais (tesoureiro, operadores) são convidados por **Configurações > Convidar**.

## Limites do plano gratuito

- **Supabase Free não faz backup**. Exporte os lançamentos (Relatórios > Exportações) e o relatório mensal em PDF todo mês e guarde fora do sistema. Projetos sem uso por 7 dias são pausados; basta reativar no painel.
- Storage gratuito de 1 GB: comprovantes devem ser PDF ou fotos comprimidas (limite de cerca de 4 MB por arquivo, por causa do limite de envio da Vercel).
- Vercel Hobby: tarefas agendadas rodam no máximo uma vez por dia, o que limita a sincronização automática da Fase 3.

## Desenvolvimento

```bash
npm install
cp .env.example .env.local   # preencha com um projeto de teste, nunca com dados reais da igreja
npm run dev
```

Verificações:

```bash
npm run lint
npm run typecheck
npm test                      # funções de dinheiro e CSV
DATABASE_URL=postgres://... npm run test:db   # regras do banco num Postgres vazio
```

Os testes do banco rodam num Postgres comum: `supabase/tests/00_supabase_stub.sql` simula o mínimo de `auth` e `storage`. Eles cobrem partidas dobradas, imutabilidade, estorno, transferência, tarifa, fundos, caixa, fechamento de mês, permissões por perfil e isolamento entre igrejas.

Ao mudar o banco, crie uma migração nova em `supabase/migrations/` e regenere o arquivo único com `bash supabase/gerar-instalar.sh`.

## Segurança

- Nunca peça nem guarde senha de banco. Integrações usarão apenas APIs oficiais, com credenciais só no servidor.
- Toda regra financeira está no banco (funções e RLS), não só na tela.
- Lançamentos não são editados nem apagados: correções são feitas por estorno.
- Não use dados reais da igreja em ambientes de teste ou previews públicos.
