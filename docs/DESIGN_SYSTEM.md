# Design system da interface

O Assistente Codex Telegram é um utilitário operacional e de configuração para macOS. A interface deve parecer um console nativo do sistema, não um painel web adaptado nem uma peça promocional.

## Referência

O design segue o Human Interface Guidelines da Apple e usa componentes nativos do SwiftUI para macOS 14 ou mais recente. Novas telas devem preferir `NavigationSplitView`, `List`, `GroupBox`, `LabeledContent`, toolbar, menus, controles do sistema e SF Symbols.

Não existe paleta de marca fixa. A cor de destaque vem da preferência do macOS. Verde, laranja e vermelho aparecem apenas com significado de estado: sucesso ou conexão; atenção ou transição; erro ou risco. Texto, fundos, separadores e materiais usam estilos semânticos do sistema para funcionar em modo claro, escuro, alto contraste e diferentes cores de destaque.

## Arquitetura da informação

- **Visão geral:** concentra estado do Telegram, contadores operacionais e configurações globais do Telegram, Codex e Google Calendar.
- **Usuários:** a sidebar representa a coleção principal. Cada usuário abre um detalhe próprio com identidade, sessão e permissões.
- **Toolbar:** contém ações globais frequentes, acesso a arquivos locais e a mensagem de atividade. Estado informativo usa o posicionamento de status da toolbar.
- **Barra de menus:** permanece disponível quando a janela é fechada. Oferece o estado resumido do bot, reabertura do painel e encerramento explícito do aplicativo.
- **Ajustes:** concentra preferências do próprio aplicativo, incluindo o item de início do macOS, que vem ativado por padrão e sempre mostra se ainda depende de aprovação do sistema.
- **Detalhe:** usa leitura de cima para baixo, com cabeçalho, estado e grupos pequenos de controles relacionados. Evite voltar a misturar todas as configurações globais e todos os usuários numa única página longa.

## Componentes e medidas

As medidas compartilhadas ficam em `AssistantDesignSystem.swift`:

- escala de espaçamento baseada em 6, 12, 20 e 28 pontos;
- conteúdo limitado a 940 pontos para preservar legibilidade em janelas largas;
- campos principais de 360 pontos quando a largura fixa melhora o alinhamento;
- cantos de 10 pontos apenas em superfícies auxiliares, zonas de arraste e indicadores;
- `AssistantSection` para grupos curtos, `AssistantStatusBadge` para estados e `AssistantMetric` para o resumo operacional.

Não aninhe caixas apenas para decoração. Prefira alinhamento, espaçamento e `Divider` para separar linhas dentro de uma seção.

## Conteúdo e segurança

Os textos devem explicar a consequência real de cada permissão perto do controle. Diferencie sempre:

- usuário autorizado de ID ainda pendente;
- leitura de leitura e escrita;
- configuração local de calendário da permissão efetivamente concedida no Google;
- bot parado, iniciando, conectado e em erro;
- sessão Codex ativa de nova sessão.

A interface nunca deve sugerir acesso mais amplo do que o perfil realmente concede. Ações destrutivas usam `role: .destructive`, rótulo textual ou ajuda acessível e confirmação quando a perda de contexto não é imediatamente reversível.

## Acessibilidade e adaptação

- Use rótulos visíveis; ícones isolados precisam de `.help` e nome acessível.
- Não comunique estado somente por cor: combine cor, símbolo e texto.
- Preserve seleção por teclado e o comportamento nativo da sidebar.
- O botão **Fechar** fecha somente a janela principal; o assistente e o bot continuam ativos exclusivamente na barra de menus, sem presença no Dock ou no alternador ⌘-Tab, até **Abrir painel** restaurar o app ou **Encerrar Assistente** finalizá-lo.
- Permita redimensionamento; a sidebar tem largura flexível e o detalhe rola verticalmente.
- Teste modo claro, modo escuro, tamanho de sidebar do sistema e VoiceOver antes de introduzir componentes personalizados.
