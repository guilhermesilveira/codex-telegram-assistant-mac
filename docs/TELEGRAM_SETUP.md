# Criar e conectar o bot do Telegram

## 1. Criar o bot no celular

1. Abra o Telegram e procure pelo usuário verificado `@BotFather`.
2. Toque em **Start** ou envie `/start`.
3. Envie `/newbot`.
4. Escolha o nome visível, por exemplo `Assistente do Guilherme`.
5. Escolha um username que termine em `bot`, por exemplo `assistente_guilherme_bot`.
6. O BotFather mostrará um token semelhante a `123456789:AA...`. Não envie esse token em conversas e não o coloque no GitHub.
7. Copie o token diretamente para o campo **Token fornecido pelo BotFather** no aplicativo do Mac.
8. Clique em **Salvar no Keychain**.

Recomendação adicional no BotFather:

1. Envie `/setjoingroups`.
2. Selecione o bot.
3. Escolha **Disable** para impedir que ele seja adicionado a grupos.

Mesmo que isso não seja feito, o aplicativo rejeita todos os chats que não sejam privados.

## 2. Validar e iniciar

1. Confirme que o aplicativo mostra `login encontrado` na seção do Codex.
2. Clique em **Iniciar bot**.
3. O status deve mudar para `Ativo como @nome_do_bot`.

O aplicativo usa long polling. Ele não abre portas no Mac e não precisa de domínio, webhook ou túnel público.

## 3. Cadastrar seu usuário sem expor o ID

1. Clique em **Gerar código de pareamento** no Mac.
2. No celular, escaneie o QR code exibido, abra a conversa privada no Telegram e toque em **Start**. Como alternativa, envie `/parear CODIGO`, usando os 8 dígitos exibidos no aplicativo.
3. O aplicativo adicionará o seu `user_id` numérico somente se o código estiver correto e ainda dentro dos 60 segundos.
4. O bot confirmará o pareamento.
5. Repita o processo presencialmente para cada pessoa que você queira autorizar.

Fora da janela de 60 segundos, mensagens de IDs desconhecidos são descartadas silenciosamente.

## Sessões e histórico

Cada usuário autorizado conversa com uma sessão própria do Codex. As mensagens seguintes retomam essa mesma sessão automaticamente.

- Digite `/` no Telegram para abrir o menu com `/ajuda`, `/calendarios` e `/nova_sessao`.
- Envie `/nova_sessao` ou `NOVA SESSÃO` para encerrar o vínculo atual e fazer a próxima mensagem iniciar uma conversa nova.
- O bot avisa quando o Codex registra uma compactação automática de uma sessão longa.
- Comandos determinísticos do bot, como ajuda e operações de calendário, não criam turnos na sessão principal.

## 4. Dar acesso às pastas

1. Selecione a pessoa na barra lateral.
2. Arraste uma pasta do Finder para a área tracejada ou use **Adicionar pasta…**.
3. Escolha o acesso:
   - **Somente leitura:** o Codex pode ler e listar, mas não alterar.
   - **Leitura e escrita:** o Codex também pode criar, editar, mover e apagar dentro dela.
4. Repita para quantas pastas forem necessárias.

As permissões são independentes por usuário. Duas pessoas podem enxergar pastas diferentes ou ter acessos diferentes à mesma pasta.

## 5. Manter funcionando

- Ative **Abrir no login** para o macOS abrir o aplicativo ao iniciar sua sessão.
- Ative **Iniciar bot ao abrir** para conectar automaticamente quando o token já estiver no Keychain.
- Sempre que concluir uma conexão, o bot envia **Estou no ar** para cada usuário autorizado com ID válido.
- O Mac precisa estar ligado, conectado à internet e com a sessão iniciada.

## Revogar acesso

- Para uma pessoa: remova-a da barra lateral do aplicativo.
- Para uma pasta: use a lixeira ao lado da permissão.
- Para invalidar o bot inteiro: no BotFather, use `/revoke` e depois salve o novo token no aplicativo.

Chats com bots do Telegram não são conversas secretas com criptografia ponta a ponta. Não envie senhas, tokens ou outros segredos ao bot.
