# Entrega de profissionalização

Solicitação: implementar os itens 1–5 e 7–9 propostos ao usuário; excluir o item 6 (PiP, temporizador, velocidade, bloqueio de toques e transmissão externa). Incluir skeletons específicos por tela.

## Escopo e validação

- [ ] Reprodução: recuperação limitada da mesma fonte, posição preservada, cancelamento e etapas de preparação; teste de perda de rede sem mudança silenciosa de provedor.
- [ ] Conta: perfis, histórico/favoritos/preferências por conta, vínculo explícito da TV e sincronização Local/Online com sessões já autenticadas. Testar isolamento, conflitos e repetição.
- [ ] Atualização: assinatura Android persistente e privada, consulta de versão/notas/download, verificação da assinatura de duas builds.
- [ ] Diagnóstico: relatório explícito e registros limitados/sanitizados sem credenciais nem URLs de mídia.
- [ ] Interface: estados consistentes, acessibilidade, skeleton Home/busca/detalhes/Ao vivo/conta e redução de movimento.
- [ ] Ao vivo: programação, favoritos, último canal e estado de cada fonte sem excluir opções indisponíveis.
- [ ] Busca: tolerância a erros apenas por título (ajuste solicitado pelo usuário), filtro por disponibilidade, paginação sem duplicatas.
- [ ] Qualidade: testes unitários, integração da API, migração com backup, fluxos no simulador e pacotes verificados.

As credenciais de assinatura ficam fora do repositório público, em armazenamento local protegido e secrets do GitHub. Migrações preservam os dados por aparelho e associam contas/perfis sem conceder acesso de outra conta. O resultado de cada teste e limitações de aparelho físico devem ser registrados antes da entrega.


## Build 37 — implementação e validação local

- Skeletons distintos: Início, catálogo, busca, Minha lista, detalhes, Ao vivo e conta. Sem atraso artificial; respeitam redução de movimento e leitor de tela.
- Seleção de múltiplas contas e botão de adicionar exclusivos da Samsung. iPhone e Android mantêm o fluxo normal de login. Senhas nunca são armazenadas; sessões de cada servidor permanecem separadas.
- Perfis, vínculo explícito da TV e histórico por conta dependem da API com migração 0050. A migração agrega os dados de instalações anteriores sem apagar as linhas originais.
- Busca somente por títulos, com aproximação de digitação e filtro por fonte cadastrada; nenhuma busca por créditos.
- Recuperação limitada da mesma fonte, fila criptografada de progresso e relatório explícito com dados sanitizados.
- Grade preserva todas as opções; favoritos, recentes, última fonte e resultado da última tentativa. A existência de uma fonte não garante disponibilidade do provedor.
- Atualizações pela página oficial deste repositório; assinatura Android fixa. A primeira troca da assinatura antiga exige reinstalação; as seguintes usam a mesma identidade.

Validação local: análise Flutter sem avisos; 129 testes Flutter e 20 testes JavaScript passaram. Nove cenários reais da API passaram com contas temporárias removidas ao final, cobrindo isolamento, migração, código de TV, sincronização e privacidade. Backup privado antes da migração local. Compilação Web de validação aprovada.

Pendente antes da entrega: executar os testes nativos no simulador/emulador, verificar o certificado de duas operações de assinatura, publicar API e pacotes verificados. Áudio audível, rede móvel real e disponibilidade das fontes precisam ser distinguidos dos testes sintéticos.
