# Segurança

## Fronteiras de confiança

O aplicativo trata como não confiáveis:

- todo conteúdo recebido do Telegram;
- nomes e conteúdo de anexos;
- instruções encontradas em documentos ou páginas pesquisadas;
- comandos propostos pelo modelo.

## Controles implementados

1. **Autorização antes do conteúdo:** `chat.type` deve ser `private` e `from.id` deve constar na configuração. A checagem acontece antes de baixar anexos ou invocar o Codex.
2. **Pareamento deliberado:** um desconhecido só pode ser cadastrado ao enviar o código temporário de 8 dígitos exibido no Mac durante a janela de 60 segundos, digitado manualmente ou recebido no payload exato do deep link mostrado como QR code.
3. **Segredo separado:** o token do Telegram fica no Keychain. O ambiente entregue ao Codex contém apenas variáveis não secretas explicitamente permitidas.
4. **Codex isolado:** a aplicação usa um `CODEX_HOME` próprio e uma configuração gerada. Ela não herda o `sandbox_mode`, plugins, MCPs ou regras do Codex pessoal do usuário.
5. **Negação por padrão:** o perfil define `:root = deny`, reabre apenas `:minimal`, a pasta temporária da execução e os caminhos concedidos ao usuário.
6. **Sem bypass:** o runner não usa `danger-full-access`, `--add-dir`, `--sandbox` legado ou qualquer flag de bypass.
7. **Rede separada:** comandos locais ficam sem rede. Quando habilitada, a pesquisa usa a ferramenta web nativa do Codex.
8. **Sem shell direto:** o texto do Telegram entra pelo `stdin` do `codex exec`; nunca é interpolado numa linha de shell.
9. **Anexos controlados:** tamanho máximo configurável, nome local aleatório, permissões `0600` e remoção após o trabalho.
10. **Fila sequencial:** apenas uma solicitação é processada por vez, com limite de 15 minutos. Até 50 pedidos autorizados podem aguardar; os contadores da janela representam a fila local real.
11. **Sessões isoladas por usuário:** cada `user_id` possui um `thread_id` próprio persistido com permissão `0600`; a aplicação sempre retoma o identificador exato e nunca usa `--last`.
12. **Modelos descobertos localmente:** o seletor consulta `model/list` no Codex App Server com ambiente filtrado e nunca recebe o token do Telegram.
13. **Calendar delimitado pelo Google:** a service account não possui papéis IAM no projeto. Ela só alcança calendários compartilhados explicitamente, e o aplicativo ainda aplica uma lista de acesso por `user_id` do Telegram.
14. **Escrita confirmada:** criar ou apagar um evento exige um código temporário vinculado ao usuário e ao chat, válido por dez minutos e consumido uma única vez.
15. **Chave fora do agente:** a chave JSON fica em `Credentials/` com modo `0600`, fora do Git e nunca é incluída nas permissões de arquivo entregues ao Codex.
16. **Aviso de disponibilidade restrito:** a mensagem automática de inicialização é enviada somente aos IDs numéricos positivos presentes na lista local de usuários autorizados; IDs pendentes, inválidos e duplicados são ignorados.

## Limitações importantes

- Permission profiles do Codex ainda são uma funcionalidade beta. O aplicativo deve ser testado novamente quando o Codex CLI for atualizado.
- `:minimal` concede leitura ao conjunto de arquivos necessário para ferramentas comuns. Ele não equivale a uma VM vazia.
- O modelo pode receber o conteúdo de arquivos autorizados para responder à solicitação. Permissão local de leitura não significa processamento totalmente offline.
- O histórico completo de cada sessão persistente fica no `CodexHome` isolado do aplicativo. **NOVA SESSÃO** apenas deixa de retomar o contexto anterior; não apaga os arquivos locais da sessão antiga.
- Se uma permissão de pasta for removida, o sandbox bloqueia novos acessos imediatamente, mas informações já vistas pelo modelo podem continuar no contexto da sessão. Inicie uma nova sessão quando também quiser descartar esse contexto anterior.
- O Telegram Bot API não oferece chats secretos ponta a ponta.
- Um usuário que controle uma conta Telegram autorizada pode solicitar qualquer ação que caiba nas permissões concedidas àquela conta.
- Pastas de escrita permitem alterações persistentes. Backups e snapshots continuam recomendados.
- A chave da service account é uma credencial persistente. Se houver suspeita de exposição, apague-a no Google Cloud IAM e gere outra.
- A permissão `writer` do Google vale para a service account inteira naquele calendário. As diferenças entre usuários do Telegram são uma segunda cerca aplicada pelo aplicativo.

Para isolamento máximo, execute o aplicativo e o Codex numa conta macOS dedicada ou numa VM com somente os diretórios necessários compartilhados.
