Build 24: habilita o Service Worker oficial da C7 nos dom�nios declarados do iOS e aguarda o carregador antes de entregar o v�deo ao motor nativo. Corrige a tentativa prematura de ler URLs que ainda n�o tinham transporte ativo. Mant�m a sele��o da maior qualidade, o player nativo e as legendas desativadas no in�cio.

Build 23: recupera uma falha temporária da API ao resolver o endereço C7. Preserva o identificador e os dados originais de cada qualidade entre a página da fonte e o player. Repete a primeira leitura quando o arquivo ainda está sendo liberado e renova uma vez a página oficial se ela mudar durante a abertura.

Prepara primeiro a maior qualidade; as demais são verificadas quando escolhidas. Erros de rede, resposta HTTP e página da fonte são diferenciados para diagnóstico. Leituras parciais não reutilizam o cache HTTP.

Mantém a preparação de magnet nos detalhes e as legendas desativadas no início de cada reprodução.

Player Flutter com motor nativo libmpv/FFmpeg. IPA ARM64 sem assinatura para reassinar no SideStore.
