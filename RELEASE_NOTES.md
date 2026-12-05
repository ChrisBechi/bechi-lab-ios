Build 46 · Restaura a navegação das capas.

Remove a expansão por gesto, foco e passagem do cursor introduzida na build 45. Um toque na capa volta a abrir os detalhes diretamente. As capas expansivas continuam cadastradas como artes dos títulos para uso nas fileiras da página inicial, sem alterar a navegação do aplicativo.

Build 36 · Novo login com mosaico do catálogo.

Formulário centralizado na horizontal e na vertical, sem header nem caixa externa pesada. O fundo ocupa a página inteira com capas inclinadas do Bechi Flix e um filtro azul que mantém o formulário legível. A logo preserva o brilho e a transparência.

O app inclui 16 capas do catálogo em WebP, com aproximadamente 230 KB no total, para mostrar o mosaico sem depender da rede. Depois de entrar e assistir, a próxima tela de login prioriza capas dos títulos vistos e semelhantes. Somente nome, identificador e arte pública são guardados no armazenamento do aparelho, separados por servidor; senha, conta e progresso não fazem parte desse cache.

Preserva escolha Online/Local, olho na senha, preenchimento automático, envio pelo teclado, indicação de carregamento e mensagens de erro. O formulário continua acessível com teclado aberto e texto ampliado em celular e tablet. O botão usa a aparência Cupertino no iOS e Material no Android.

Validação: 119 testes Flutter passaram, incluindo layouts de 320, 390 e 820 pontos, centralização, teclado, autenticação, cache isolado por servidor e falha de imagens. A atualização contém o painel de episódios da build 35, já confirmado no iPhone pelo usuário e aprovado no teste integrado corrigido do simulador.

IPA ARM64 sem assinatura para reassinar no SideStore. APK ARM64 de teste; uma assinatura diferente da instalação anterior exige desinstalar a cópia antiga, apagando login e dados locais no Android.
