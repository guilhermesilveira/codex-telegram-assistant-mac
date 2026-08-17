# Guia de desenvolvimento

Este projeto privilegia clareza, segurança e mudanças pequenas que possam ser
validadas e revertidas com facilidade. Toda alteração concluída deve chegar ao
repositório remoto; trabalho pronto não deve permanecer apenas no checkout
local.

## Práticas de código

- Mantenha cada mudança coesa e limitada ao problema que ela resolve.
- Prefira nomes que expressem intenção, funções curtas e dependências explícitas.
- Preserve a separação entre interface, persistência, integrações externas e
  regras de autorização.
- Trate erros nos limites do sistema e apresente mensagens úteis sem expor
  tokens, credenciais, caminhos sensíveis ou conteúdo privado.
- Não execute texto recebido do Telegram em shell. Solicitações ao Codex devem
  ser enviadas por `stdin` e executadas com o perfil de permissões do usuário.
- Autorize usuário e chat privado antes de baixar anexos ou iniciar qualquer
  integração.
- Represente todo novo acesso a arquivos nas concessões por usuário e aplique-o
  no perfil de permissões gerado para o Codex.
- Siga [SECURITY.md](SECURITY.md) para alterações de segurança e
  [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md) para alterações de interface.
- Atualize documentação e testes junto com o comportamento que eles descrevem.

## Práticas de teste

- Corrija bugs com um teste que falhe sem a correção e passe depois dela sempre
  que o comportamento puder ser exercitado automaticamente.
- Teste caminhos de sucesso, falhas relevantes e, sobretudo, os limites de
  autorização e de acesso a arquivos.
- Evite dependência de rede, credenciais reais, relógio ou estado global nos
  testes padrão. Reserve as provas ao vivo para os scripts explicitamente
  marcados como opcionais.
- Não reduza cobertura ou enfraqueça uma asserção apenas para fazer a suíte
  passar.

Validação mínima antes de publicar qualquer mudança:

```bash
./scripts/test-direct.sh
./scripts/build-app.sh
git diff --check
```

Execute também `swift test` quando houver uma instalação completa do Xcode/Swift
Package Manager. Alterações do Google Calendar devem incluir
`./scripts/test-google-calendar-credentials.sh` quando as credenciais locais
estiverem disponíveis. As provas `./scripts/test-codex-live.sh` e
`./scripts/test-codex-session-live.sh` consomem uma invocação real do Codex e
devem ser usadas apenas quando a mudança exigir essa validação.

Construir o bundle em `dist/` não instala nem substitui o aplicativo em uso. A
instalação só deve ser feita quando for solicitada explicitamente.

## Definition of done

Antes de considerar uma alteração concluída:

1. Revise o diff inteiro e confirme que ele contém apenas o escopo pretendido.
2. Execute a validação mínima e os testes adicionais exigidos pelo risco da
   mudança.
3. Atualize a documentação afetada.
4. Confirme que nenhum token, credencial ou arquivo local foi incluído.
5. Faça um commit intencional diretamente em `main` e envie-o ao `origin`.
6. Confirme que o checkout está limpo e que `main` e `origin/main` apontam para
   o mesmo commit.

Não use `--force`, não reescreva histórico compartilhado e não inclua mudanças
de terceiros ou alterações não relacionadas no commit.
