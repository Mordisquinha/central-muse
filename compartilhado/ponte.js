// Ponte da Central Muse. Um arquivo só, usado pelo app de Mac e pelo de Android.
//
// Lê a tela que a pessoa já está vendo e aperta botões quando ela manda.
// Não lê cookies, tokens, senhas, armazenamento nem tráfego de rede.
// Não envia nada para fora: cada função devolve um valor para o app nativo.
//
// Tudo aqui é inferência sobre HTML que a Meta pode mudar sem aviso.
// Na dúvida, a regra é recusar e mandar a pessoa olhar a conversa.
(() => {
  const VERSAO = 1;

  const APROVAR_FORTE = /^(always allow|allow|approve|authorize|sempre permitir|permitir|aprovar|autorizar|permitir siempre|aprobar)\b/i;
  const APROVAR_FRACO = /^(confirm|accept|yes|confirmar|aceitar|aceptar|sim|sí)(?![\p{L}])/iu;
  const RECUSAR_FORTE = /^(always deny|deny|reject|decline|don['’]t allow|do not allow|sempre negar|negar|recusar|rejeitar|n[aã]o permitir|denegar|rechazar|no permitir)(?![\p{L}])/iu;
  const RECUSAR_FRACO = /^(cancel|not now|no|cancelar|agora n[aã]o|n[aã]o|ahora no)(?![\p{L}])/iu;
  const SEMPRE = /\b(always|sempre|siempre)\b/i;
  const ENVIAR = /^(send|enviar)( (a )?(message|mensagem|mensaje|prompt))?$/i;
  const PARAR = /^(stop|parar|interromper|detener)( (generating|response|resposta|de responder|muse|respuesta))?$/i;
  const CAMPO = /(message|mensagem|mensaje|ask|pergunt|pregunt|reply|respond|chat|muse)/i;
  const BUSCA = /(search|buscar|pesquis|procurar)/i;
  const COOKIES = /\bcookies?\b/i;

  const limpo = (s) => (s || '').replace(/[\u200b\ufeff]/g, '').replace(/\s+/g, ' ').trim();

  function visivel(el) {
    if (!el || !el.isConnected || el.closest('[aria-hidden="true"], [inert], [hidden]')) return false;
    const r = el.getBoundingClientRect();
    if (r.width < 2 || r.height < 2) return false;
    const e = getComputedStyle(el);
    return e.visibility !== 'hidden' && e.display !== 'none' && Number(e.opacity) !== 0;
  }

  const rotulo = (el) => limpo(el.getAttribute('aria-label') || el.innerText || el.getAttribute('title'));
  const ligado = (el) => !el.disabled && el.getAttribute('aria-disabled') !== 'true';
  const botoes = (raiz) => [...raiz.querySelectorAll('button, [role="button"], input[type="submit"]')].filter(visivel);

  function precisaEntrar() {
    const campos = document.querySelectorAll(
      'input[type="password"], input[autocomplete~="username"], input[autocomplete~="one-time-code"], [data-pel-click*="login"]');
    return [...campos].some(visivel);
  }

  // ---------- Campo de mensagem ----------

  const conteudo = (c) => ('value' in c ? c.value : c.innerText) || '';

  function botaoEnviar(campo) {
    let no = campo.parentElement;
    for (let i = 0; no && i < 7; i++, no = no.parentElement) {
      const achados = botoes(no).filter((b) => ENVIAR.test(rotulo(b)) || /send[-_]?(button|message)/i.test(b.dataset.testid || ''));
      if (achados.length === 1) return achados[0];
      if (achados.length > 1) return null;
      if (no.tagName === 'FORM') {
        const s = botoes(no).filter((b) => b.type === 'submit' && !PARAR.test(rotulo(b)));
        return s.length === 1 ? s[0] : null;
      }
    }
    return null;
  }

  function campoDeMensagem() {
    const nota = (c) => {
      const nome = limpo([c.getAttribute('aria-label'), c.getAttribute('placeholder'), c.getAttribute('aria-placeholder'),
        c.getAttribute('data-placeholder')].filter(Boolean).join(' '));
      if (BUSCA.test(nome) || c.readOnly || !ligado(c)) return 0;
      if (c.closest('[role="search"], [role="dialog"], [role="alertdialog"]')) return 0;
      return (CAMPO.test(nome) ? 2 : 0) + (botaoEnviar(c) ? 3 : 0);
    };
    const lista = [...document.querySelectorAll('textarea, [contenteditable="true"], [contenteditable=""], [contenteditable="plaintext-only"]')]
      .filter(visivel).filter((c) => !c.parentElement?.closest('[contenteditable="true"]'))
      .map((c) => ({ c, n: nota(c) })).filter((x) => x.n > 0).sort((a, b) => b.n - a.n);
    // Empate entre dois campos: melhor não adivinhar.
    if (!lista.length || (lista[1] && lista[1].n === lista[0].n)) return null;
    return lista[0].c;
  }

  const trabalhando = () => botoes(document).some((b) => PARAR.test(rotulo(b)));

  // ---------- O que o agente faz ----------

  // O botão de parar só existe enquanto a resposta é escrita. Em tarefa longa o Muse mostra o estado
  // na etiqueta do avatar: parado, ela traz só o nome; ocupado, traz também "está processando".
  const REPOUSO = /^(conectad[oa]|connected|on-?line|dispon[ií]vel|available|(est[aá] |is )?(ocios[oa]|idle))$/i;
  // Só verbo de ação conta como trabalho ("processando", "searching"). Outra palavra aparece, sem acender o azul.
  const TRABALHO = /\p{L}(ndo|ing)(?!\p{L})/iu;
  const INATIVO = /(inativ|inactiv|dormindo|sleeping|asleep|ausente|\baway\b|pausad|paused)/i;

  function atividade() {
    const p = document.querySelector('[data-hatch-avatar-accessory="status-pill"][aria-label]');
    if (!p) return null;
    const dono = limpo(p.getAttribute('aria-label')), tudo = limpo(p.textContent);
    const t = limpo((tudo.startsWith(dono) ? tudo.slice(dono.length) : tudo).replace(/^[^\p{L}\p{N}]+/u, ''));
    return t && t.length <= 60 && !REPOUSO.test(t) ? t : null;
  }

  // ---------- Avatar ----------

  // O Muse desenha o avatar como um vídeo curto em loop e troca o vídeo conforme o que o agente faz.
  function avatar() {
    const camadas = [...document.querySelectorAll(
      'video[data-hatch-media-owner="avatar-layer"][data-hatch-avatar-layer="ready"][data-hatch-avatar-slot="current"]')];
    const largura = (v) => v.getBoundingClientRect().width;
    const v = camadas.sort((a, b) => largura(b) - largura(a))[0];
    return v?.currentSrc?.startsWith('blob:') ? v.currentSrc : null;
  }

  // ---------- Nome ----------

  // O nome que o agente tem no Muse, escrito na etiqueta do avatar.
  function nome() {
    const alvo = document.querySelector('[data-hatch-avatar-accessory="status-pill"][aria-label]')
      || document.querySelector('[data-hatch-avatar-interaction][role="button"][aria-label]')
      || document.querySelector('[data-hatch-speech-bubble-name-visible][title]');
    const n = limpo(alvo?.getAttribute('aria-label') || alvo?.getAttribute('title'));
    return n && n.length <= 40 ? n : null;
  }

  // ---------- Pedidos de aprovação ----------

  function tipo(r) {
    if (RECUSAR_FORTE.test(r)) return { t: 'recusar', forte: true };
    if (APROVAR_FORTE.test(r)) return { t: 'aprovar', forte: true };
    if (RECUSAR_FRACO.test(r)) return { t: 'recusar', forte: false };
    if (APROVAR_FRACO.test(r)) return { t: 'aprovar', forte: false };
    return null;
  }

  function resumo(s) {
    let h = 5381;
    for (let i = 0; i < s.length; i++) h = ((h * 33) ^ s.charCodeAt(i)) >>> 0;
    return h.toString(36);
  }

  function textoSemBotoes(no) {
    let saida = '';
    const anda = (n) => {
      if (n.nodeType === 3) { saida += n.nodeValue; return; }
      if (n.nodeType !== 1 || /^(SCRIPT|STYLE|BUTTON|TEXTAREA|INPUT|SVG)$/i.test(n.tagName) || n.getAttribute('role') === 'button') return;
      if (n.getAttribute('aria-hidden') === 'true' || n.hidden) return;
      const bloco = getComputedStyle(n).display !== 'inline';
      if (bloco) saida += '\n';
      n.childNodes.forEach(anda);
      if (bloco) saida += '\n';
    };
    anda(no);
    return saida.split('\n').map(limpo).filter(Boolean).join('\n');
  }

  function pedidos() {
    const classificados = botoes(document).map((el) => ({ el, r: rotulo(el), k: tipo(rotulo(el)) })).filter((b) => b.k);
    const grupos = new Map();
    for (const b of classificados.filter((x) => x.k.t === 'aprovar')) {
      let no = b.el.parentElement;
      for (let i = 0; no && no !== document.body && i < 6; i++, no = no.parentElement) {
        if (classificados.some((x) => x.k.t === 'recusar' && no.contains(x.el))) { grupos.set(no, true); break; }
      }
    }
    const nos = [...grupos.keys()];
    const saida = [];
    for (const no of nos) {
      if (nos.some((outro) => outro !== no && no.contains(outro))) continue;
      const opcoes = classificados.filter((b) => no.contains(b.el));
      const forte = opcoes.some((b) => b.k.forte);
      if (!forte && no.closest('[role="dialog"], [role="alertdialog"]')) continue;

      let caixa = no;
      for (let i = 0; i < 4 && textoSemBotoes(caixa).length < 12; i++) {
        const pai = caixa.parentElement;
        if (!pai || pai === document.body) break;
        if (nos.some((outro) => outro !== no && pai.contains(outro))) break;
        if (pai.querySelector('textarea, [contenteditable="true"]')) break;
        caixa = pai;
      }
      const texto = textoSemBotoes(caixa);
      if (texto.length < 12 || COOKIES.test(texto)) continue;

      const nomes = opcoes.map((b) => b.r);
      const linhas = texto.split('\n');
      saida.push({
        id: resumo(texto + '|' + nomes.join('|')),
        titulo: linhas[0].slice(0, 160),
        texto: linhas.slice(1).join('\n').slice(0, 1200),
        cortado: linhas[0].length > 160 || linhas.slice(1).join('\n').length > 1200,
        ambiguo: new Set(nomes).size !== nomes.length,
        opcoes: opcoes.map((b) => ({ rotulo: b.r, tipo: b.k.t, sempre: SEMPRE.test(b.r), ligado: ligado(b.el), _el: b.el })),
      });
    }
    // Dois pedidos idênticos na tela: não dá para saber qual a pessoa quis.
    for (const p of saida) if (saida.filter((o) => o.id === p.id).length > 1) p.ambiguo = true;
    return saida;
  }

  // ---------- O que o app nativo chama ----------

  const ponte = {
    estado() {
      if (precisaEntrar()) return { versao: VERSAO, situacao: 'entrar', rascunho: false, pedidos: [] };
      const campo = campoDeMensagem();
      const lista = pedidos().map((p) => ({ ...p, opcoes: p.opcoes.map(({ _el, ...o }) => o) }));
      const faz = atividade();
      const parado = !!faz && INATIVO.test(faz);
      const situacao = trabalhando() || (faz && !parado && TRABALHO.test(faz)) ? 'trabalhando' : parado && campo ? 'inativo' : campo ? 'pronto' : 'desconhecida';
      return { versao: VERSAO, situacao, rascunho: !!campo && limpo(conteudo(campo)) !== '', pedidos: lista, avatar: avatar(), nome: nome(), atividade: faz, pulso: ponte.pulso() };
    },

    // Leitura mínima, várias vezes por segundo: quando muda, o app faz a leitura completa.
    pulso: () => `${atividade() || ''}|${avatar() || ''}`,

    // Os bytes do vídeo do avatar, em base64. Só aceita o endereço que a própria página está usando.
    async baixarAvatar(endereco) {
      if (endereco !== avatar()) return null;
      const arquivo = await (await fetch(endereco)).blob();
      if (arquivo.type !== 'video/mp4' || arquivo.size > 6e6) return null;
      return await new Promise((pronto) => {
        const leitor = new FileReader();
        leitor.onload = () => pronto(String(leitor.result).split(',')[1]);
        leitor.onerror = () => pronto(null);
        leitor.readAsDataURL(arquivo);
      });
    },

    // Passo 1 do envio. Nunca escreve por cima de um rascunho.
    escrever(texto) {
      if (precisaEntrar()) return 'entrar';
      const campo = campoDeMensagem();
      if (!campo) return 'sem_campo';
      if (limpo(conteudo(campo)) !== '') return 'rascunho';
      campo.focus();
      if ('value' in campo) {
        Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(campo, texto);
        campo.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: texto }));
      } else {
        const faixa = document.createRange();
        faixa.selectNodeContents(campo);
        const s = getSelection();
        s.removeAllRanges();
        s.addRange(faixa);
        document.execCommand('insertText', false, texto);
      }
      return limpo(conteudo(campo)) === limpo(texto) ? 'ok' : 'nao_escreveu';
    },

    // Passo 2. Só aperta se o campo ainda tiver exatamente o texto pedido.
    apertarEnviar(texto) {
      const campo = campoDeMensagem();
      if (!campo) return 'sem_campo';
      if (limpo(conteudo(campo)) !== limpo(texto)) return 'mudou';
      const b = botaoEnviar(campo);
      if (!b) return 'sem_botao';
      if (!ligado(b)) return 'desligado';
      b.click();
      return 'ok';
    },

    // Passo 3. Campo vazio depois do clique é o sinal de que a página aceitou.
    conferir(texto) {
      const campo = campoDeMensagem();
      if (!campo) return 'incerto';
      const agora = limpo(conteudo(campo));
      return agora === '' ? 'enviado' : agora === limpo(texto) ? 'parado' : 'incerto';
    },

    // Só aperta se o pedido na tela for idêntico ao que a pessoa leu no app.
    decidir(id, nome) {
      const iguais = pedidos().filter((p) => p.id === id);
      if (!iguais.length) return 'sumiu';
      if (iguais.length > 1 || iguais[0].ambiguo) return 'ambiguo';
      const o = iguais[0].opcoes.filter((x) => x.rotulo === nome);
      if (o.length !== 1) return 'ambiguo';
      if (!ligado(o[0]._el)) return 'desligado';
      o[0]._el.click();
      return 'ok';
    },

    // Estrutura da tela para ajustar a ponte. Sem texto de conversa:
    // rótulo desconhecido vira só o tamanho dele.
    diagnostico() {
      const nome = (r) => (tipo(r) || ENVIAR.test(r) || PARAR.test(r) ? r : `(${r.length} letras)`);
      return {
        versao: VERSAO,
        situacao: ponte.estado().situacao,
        campos: [...document.querySelectorAll('textarea, input:not([type="hidden"]), [contenteditable], [role="textbox"]')].slice(0, 20).map((c) => ({
          marca: c.tagName, tipo: c.getAttribute('type'), papel: c.getAttribute('role'), editavel: c.getAttribute('contenteditable'),
          dica: c.getAttribute('placeholder') || c.getAttribute('aria-label') ? 'tem' : 'não tem', visivel: visivel(c), escolhido: c === campoDeMensagem(),
        })),
        botoes: botoes(document).slice(0, 80).map((b) => ({
          rotulo: nome(rotulo(b)), tipo: b.type || null, teste: b.dataset.testid || null, slot: b.dataset.slot || null, ligado: ligado(b),
        })),
      };
    },
  };
  return ponte;
})()
