# Assistente Codex Telegram para macOS

Aplicativo macOS nativo que recebe mensagens privadas do Telegram, autoriza o remetente pelo `user_id` numérico e executa cada solicitação no Codex CLI com permissões de arquivos diferentes para cada usuário.

A interface segue o design system nativo do macOS para utilitários operacionais: visão geral para estado e configurações globais, sidebar para a coleção de usuários, detalhe separado para permissões, SF Symbols, cor de destaque do sistema e cores semânticas para sucesso, atenção e erro. A especificação completa está em [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md).

## O que já funciona

- Token do Telegram armazenado no Keychain do macOS.
- Long polling oficial da Telegram Bot API, sem servidor público ou porta aberta.
- Rejeição silenciosa de usuários desconhecidos e de qualquer chat que não seja privado.
- Pareamento temporário por código de 8 dígitos para descobrir o `user_id` sem usar bots de terceiros.
- QR code temporário que abre a conversa privada com o código de pareamento preparado no Telegram.
- Pastas de somente leitura e de leitura/escrita configuradas por usuário.
- Arrastar pastas para a janela ou selecioná-las pelo Finder.
- Perfil de permissões do Codex gerado separadamente para cada solicitação.
- Todo o disco negado por padrão, exceto o conjunto mínimo necessário ao runtime e as pastas autorizadas.
- Pesquisa web pela ferramenta nativa do Codex, sem liberar rede para comandos de shell.
- Texto, imagens, documentos e mensagens de voz.
- Transcrição de voz pelo framework Speech do macOS.
- Resposta opcional também em áudio, usando `say` e `ffmpeg` locais.
- Seletor preenchido dinamicamente pelos modelos visíveis da conta no Codex App Server.
- Uma sessão persistente do Codex por usuário, retomada entre mensagens sem reconstituir o histórico manualmente.
- Comando `/nova_sessao` ou `NOVA SESSÃO` e botão no Mac para começar outro contexto.
- Menu nativo de comandos no Telegram: ao digitar `/`, aparecem `/ajuda`, `/calendarios` e `/nova_sessao`.
- Aviso no Telegram quando o Codex registrar uma compactação automática da sessão.
- Fila de até 50 solicitações enquanto uma execução está ativa, com contadores de trabalhos rodando e aguardando na janela.
- Item permanente na barra de menus do macOS: o botão **Fechar** esconde a janela e retira o app do Dock e do alternador ⌘-Tab sem parar o bot; **Abrir painel** restaura a janela e a presença normal do app.
- Aviso **Estou no ar** enviado a cada usuário autorizado sempre que o bot se conecta.
- Google Calendar por service account, com calendários e acesso de leitura/escrita separados por usuário do Telegram.
- Interpretação em português de consultas e criações de agenda; qualquer escrita exige confirmação com código temporário.
- Ambiente do processo Codex filtrado; o token do Telegram nunca é repassado.
- Execução sequencial, limite de 15 minutos e limpeza dos anexos temporários depois da resposta.

## Instalação

Requisitos:

- macOS 14 ou mais recente.
- Swift 6.3.3 gerenciado pelo [Swiftly](https://github.com/swiftlang/swiftly)
  ou uma instalação compatível do Xcode.
- Codex CLI instalado e autenticado com `codex login` ou pelo aplicativo Codex/ChatGPT.
- `ffmpeg` apenas para respostas em áudio.

Para instalar o toolchain sem depender de um Xcode completo:

```bash
brew install swiftly
swiftly init --assume-yes
```

Abra um terminal novo após a primeira instalação. O arquivo `.swift-version`
faz o Swiftly selecionar automaticamente a versão validada pelo projeto.

```bash
./scripts/install.sh
open "$HOME/Applications/Assistente Codex Telegram.app"
```

O aplicativo é instalado em `~/Applications`. Configurações e arquivos temporários ficam em `~/Library/Application Support/Codex Telegram Assistant`. O token não fica nessa pasta: ele permanece no Keychain.

Por padrão, o app se registra para abrir automaticamente ao iniciar a sessão do Mac. Essa opção pode ser desativada no checkbox **Iniciar automaticamente ao ligar o Mac**, disponível em Ajustes e na visão geral.

O vínculo entre cada `user_id` do Telegram e sua sessão do Codex fica em `codex-sessions.json`, com permissão local `0600`. O histórico completo da sessão é mantido pelo próprio Codex dentro do `CodexHome` isolado do aplicativo. Na primeira execução desta versão, as até 20 interações do formato antigo são importadas uma única vez para a nova sessão.

Para começar outra conversa sem reaproveitar o contexto anterior, envie `/nova_sessao` ou `NOVA SESSÃO` ao bot. A sessão anterior continua armazenada localmente, mas deixa de ser retomada pelo bot.

Ao iniciar, o aplicativo registra o menu de comandos nos chats privados do Telegram. O Codex também recebe a descrição desses comandos em cada solicitação, para responder corretamente quando a pessoa perguntar pelos recursos do bot.

## Configuração rápida

O passo a passo completo está em [docs/TELEGRAM_SETUP.md](docs/TELEGRAM_SETUP.md).
Para compartilhar calendários, consulte [docs/GOOGLE_CALENDAR_SETUP.md](docs/GOOGLE_CALENDAR_SETUP.md).

1. Crie o bot com o `@BotFather`.
2. Cole o token no campo seguro do aplicativo e salve no Keychain.
3. Inicie o bot.
4. Clique em **Gerar código de pareamento**.
5. No celular, escaneie o QR code e toque em **Start** ou envie `/parear CODIGO` em uma conversa privada com o bot.
6. Selecione o usuário recém-criado e adicione suas pastas.
7. Escolha **Somente leitura** ou **Leitura e escrita** para cada pasta.

Não é necessário enviar o token ou seu ID por chat a outra pessoa.

## Desenvolvimento

```bash
swift test
./scripts/test-direct.sh
./scripts/test-google-calendar-credentials.sh
./scripts/build-app.sh
```

`swift test` usa o framework moderno `Testing` e não exige uma instalação
completa do Xcode quando o toolchain do Swiftly está ativo. O script direto
mantém uma segunda verificação independente do SwiftPM.

Uma validação ao vivo opcional, que consome uma invocação real do Codex e testa leitura/escrita em pastas temporárias, pode ser executada com `./scripts/test-codex-live.sh`.
A retomada real de uma mesma sessão em duas invocações pode ser verificada com `./scripts/test-codex-session-live.sh`.

Leia [SECURITY.md](SECURITY.md) antes de alterar autorização, execução do Codex, anexos ou credenciais.
As práticas de código, testes e publicação estão em [CONTRIBUTING.md](CONTRIBUTING.md).

## Desinstalação

```bash
./scripts/uninstall.sh
```

O script move o aplicativo para a Lixeira e preserva os dados e o token. A remoção desses dados deve ser feita separadamente e de forma consciente.
