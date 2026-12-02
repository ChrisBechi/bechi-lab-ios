Build 33 · iOS: recuperação de erros temporários na abertura da fonte.

Ao receber HTTP 429 ou 5xx da página da fonte, o conector do iPhone tenta novamente até duas vezes, com espera progressiva. O prazo total de preparação continua limitado. Retry-After numérico ou em data HTTP é respeitado; se a fonte exigir uma espera longa, o erro é mostrado em vez de repetir antes do prazo.

A página e os dados persistentes da sessão são preservados. A interface informa que está repetindo a abertura. Ao sair do player, trocar de episódio ou encerrar a preparação, as tentativas pendentes são canceladas. Recusas de acesso, episódios ausentes e documentos de verificação humana mantêm seu tratamento próprio.

Se a falha persistir, a mensagem informa o status HTTP da página, facilitando o diagnóstico de As Telefonistas. Esta build não certifica a recuperação da fonte no iPhone real; precisa de nova conferência após a instalação.

Inclui Online/Local e as demais mudanças da build 32. IPA ARM64 sem assinatura para reassinar no SideStore. APK ARM64 de teste; se a assinatura da instalação anterior for diferente, é necessário desinstalá-la, apagando o login e os dados locais do app no Android.
