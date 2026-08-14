# Conectar calendários ao bot

## Service account desta instalação

O aplicativo usa uma service account sem papéis IAM no projeto. A chave privada permanece somente neste Mac, fora do repositório.

O e-mail aparece na seção **Google Calendar** do aplicativo. Use o botão **Copiar e-mail** para evitar erros de digitação.

## Compartilhar um calendário

1. Abra [Google Calendar](https://calendar.google.com/) no navegador.
2. Em **Meus calendários**, abra o menu do calendário e escolha **Configurações e compartilhamento**.
3. Em **Compartilhar com pessoas ou grupos específicos**, adicione o e-mail exibido pelo aplicativo.
4. Escolha uma permissão:
   - **Ver todos os detalhes dos eventos** para somente leitura.
   - **Fazer alterações nos eventos** para leitura e escrita.
5. Nas configurações do mesmo calendário, copie o **ID do calendário**. No calendário principal ele costuma ser o e-mail da conta; em calendários secundários é um identificador próprio.

O compartilhamento feito no Google é a prova de controle do calendário. O bot não aceita uma declaração enviada pelo Telegram como prova e nunca recebe a chave da service account pelo chat.

## Liberar para um usuário do Telegram

1. No aplicativo do Mac, selecione o usuário autorizado.
2. Em **Calendários autorizados**, clique em **Adicionar calendário**.
3. Cole o ID, escolha **Somente leitura** ou **Leitura e escrita** e clique em **Verificar**.
4. O acesso só é considerado verificado quando o Google devolver `reader` ou `writer` compatível.

O mesmo calendário pode ter permissões diferentes para usuários do Telegram diferentes. Essa separação é aplicada pelo aplicativo; a ACL do Google continua sendo a fronteira externa da service account.

## Usar pelo Telegram

Exemplos de leitura:

- `Quais são meus compromissos na agenda amanhã?`
- `Mostre a agenda da semana no calendário Pessoal.`
- `/calendarios`

Exemplos de escrita:

- `Marque Dentista amanhã às 14h por uma hora no calendário Pessoal.`
- `Apague do calendário Pessoal o evento com ID abc123.`

O bot apresenta os dados interpretados e fornece um código, por exemplo `CONFIRMAR A1B2C3`. Nada é criado ou apagado antes dessa confirmação. O código expira em dez minutos e só funciona para o mesmo usuário e chat.

## Revogar

- Para um usuário do Telegram: remova o calendário da lista daquele usuário no aplicativo.
- Para toda a instalação: remova a service account do compartilhamento no Google Calendar.
- Se a chave local for exposta: apague a chave no Google Cloud IAM, gere outra e substitua o arquivo local.
