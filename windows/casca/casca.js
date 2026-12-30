// A moldura do app no Windows. Recebe o estado inteiro do C# e devolve só o que a pessoa clicou.
// Texto que veio do Muse entra sempre como texto, nunca como HTML.
(() => {
  const app = window.chrome.webview;
  const mandar = (acao, mais = {}) => app.postMessage({ acao, ...mais });
  const $ = (id) => document.getElementById(id);
  const parado = matchMedia('(prefers-reduced-motion: reduce)');
  let E = null, janelaAberta = '';

  /** h('div.classe', {onclick, ...}, filhos) */
  function h(marca, props = {}, ...filhos) {
    const [nome, ...classes] = marca.split('.');
    const n = document.createElement(nome);
    if (classes.length) n.className = classes.join(' ');
    for (const [k, v] of Object.entries(props)) k in n ? (n[k] = v) : n.setAttribute(k, v);
    n.append(...filhos.filter((f) => f != null));
    return n;
  }
  function icone(nome) {
    const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), u = document.createElementNS(s.namespaceURI, 'use');
    s.setAttribute('class', 'i'); s.setAttribute('aria-hidden', 'true'); u.setAttribute('href', '#d-' + nome); s.append(u);
    return s;
  }
  const trocarIcone = (s, nome) => { const u = s.firstChild; if (u.getAttribute('href') !== '#d-' + nome) u.setAttribute('href', '#d-' + nome); };
  const texto = (n, t) => { if (n.textContent !== t) n.textContent = t; };
  const canto = (e, lado = 'left') => {
    const r = e.currentTarget.getBoundingClientRect(), d = devicePixelRatio;
    return { x: Math.round(r[lado] * d), y: Math.round((r.bottom + 4) * d) };
  };

  /** Mantém um elemento por chave: assim o vídeo do avatar não recomeça a cada mudança. */
  function lista(caixa, criar) {
    const vivos = new Map();
    return (dados, chave) => {
      const agora = new Set(dados.map(chave));
      for (const [k, v] of vivos) if (!agora.has(k)) { v.el.remove(); vivos.delete(k); }
      dados.forEach((d, i) => {
        const k = chave(d);
        if (!vivos.has(k)) vivos.set(k, criar(d));
        const v = vivos.get(k);
        v.mudar(d);
        if (caixa.children[i] !== v.el) caixa.insertBefore(v.el, caixa.children[i] ?? null);
      });
    };
  }

  function avatar(tamanho = '') {
    const iniciais = h('span'), ponto = h('i'), el = h('span', { 'aria-hidden': 'true' }, iniciais, ponto);
    let video = null;
    const tocar = (pausada) => { if (video) parado.matches || pausada ? video.pause() : video.play().catch(() => {}); };
    return {
      el,
      mudar(c) {
        el.className = `avatar ${tamanho} ${c.ponto} ${c.pausada ? 'pausada' : ''}`;
        el.style.setProperty('--c', c.hex);
        texto(iniciais, c.iniciais);
        if ((video?.src ?? null) !== c.avatar) {
          const velho = video;
          video = null;
          if (c.avatar) {
            // O antigo só sai quando o novo tem imagem: a troca não pisca.
            const novo = video = h('video', { src: c.avatar, loop: true, muted: true, playsInline: true, disablePictureInPicture: true });
            novo.addEventListener('loadeddata', () => velho?.remove(), { once: true });
            novo.addEventListener('error', () => { novo.remove(); if (video === novo) velho?.remove(); }, { once: true });
            el.insertBefore(novo, ponto);
          } else velho?.remove();
        }
        tocar(c.pausada);
      },
    };
  }

  // ---------- Barra lateral ----------

  function lugar(tela, desenho, nome) {
    const n = h('span.conta'), el = h('button.item', { onclick: () => mandar('ir', { tela }) }, icone(desenho), h('span.nomes', {}, nome), n);
    $('lugares').append(el);
    return (quantos) => { el.setAttribute('aria-current', E.tela === tela && E.contas.length > 0); texto(n, quantos ? String(quantos) : ''); };
  }
  const lugarMural = lugar('mural', 'colunas', 'Todos os agentes'), lugarPedidos = lugar('aprovacoes', 'selo', 'Aprovações');

  let arrastado = null;
  const agentes = lista($('agentes'), (c) => {
    const a = avatar(), nome = h('b'), estado = h('small'), pedidos = h('span.pedidos');
    const limpar = () => document.querySelectorAll('.antes,.depois').forEach((x) => x.classList.remove('antes', 'depois'));
    const embaixo = (e) => { const r = el.getBoundingClientRect(); return e.clientY > r.top + r.height / 2; };
    const el = h('button.item', {
      draggable: true,
      onclick: () => mandar('ir', { tela: 'agente', id: c.id }),
      oncontextmenu: (e) => { e.preventDefault(); const d = devicePixelRatio; mandar('menuDoAgente', { id: c.id, x: Math.round(e.clientX * d), y: Math.round(e.clientY * d) }); },
      ondragstart: (e) => { arrastado = c.id; e.dataTransfer.effectAllowed = 'move'; el.classList.add('arrastando'); },
      ondragend: () => { arrastado = null; el.classList.remove('arrastando'); limpar(); },
      ondragover: (e) => { if (!arrastado) return; e.preventDefault(); limpar(); el.classList.add(embaixo(e) ? 'depois' : 'antes'); },
      ondrop: (e) => {
        e.preventDefault();
        if (!arrastado) return;
        const i = E.contas.findIndex((x) => x.id === c.id) + (embaixo(e) ? 1 : 0);
        mandar('mover', { id: arrastado, antesDe: E.contas[i]?.id ?? null });
      },
    }, a.el, h('span.nomes', {}, nome, estado), pedidos);
    return {
      el,
      mudar(d) {
        a.mudar(d); texto(nome, d.nome); texto(estado, d.estado); texto(pedidos, String(d.pedidos));
        pedidos.hidden = !d.pedidos;
        pedidos.setAttribute('aria-label', `${d.pedidos} pedidos de aprovação`);
        el.setAttribute('aria-current', E.tela === 'agente' && E.aberto === d.id);
      },
    };
  });

  $('menu').append(icone('pontos'));
  $('menu').onclick = (e) => mandar('menuDoApp', canto(e));
  $('adicionar').append(icone('mais'), 'Adicionar agente');
  $('adicionar').onclick = () => mandar('adicionar');
  const rotuloDaVersao = h('span');
  $('versao').append(icone('baixar'), rotuloDaVersao);
  $('versao').onclick = () => mandar('atualizar');

  // ---------- Páginas ----------

  /** O lugar onde o C# põe a página do Muse. Sem página para mostrar, explica por quê. */
  function palco(id) {
    const el = h('div.palco');
    let nota = '';
    return {
      el,
      mudar(c) {
        el.dataset.id = c.situacao === 'falha' || c.situacao === 'pausada' ? '' : id;
        const nova = el.dataset.id ? '' : c.situacao + (c.motivo ?? '');
        if (nova === nota) return;
        nota = nova;
        el.replaceChildren(...(!nova ? [] : c.situacao === 'pausada'
          ? [aviso('lua', 'Agente pausado neste PC', 'A página está fechada para poupar memória. O login continua guardado.', h('button.cheio', { onclick: () => mandar('retomar', { id }) }, 'Retomar'))]
          : [aviso('semrede', 'Sem conexão com o Muse', c.motivo ?? '', h('button.cheio', { onclick: () => mandar('inicio', { id }) }, 'Tentar de novo'))]));
      },
    };
  }
  const aviso = (desenho, titulo, frase, ...resto) => h('div.nota', {}, icone(desenho), h('h3', {}, titulo), h('p', {}, frase), ...resto);

  const mural = lista($('mural'), (c) => {
    const a = avatar('p34'), nome = h('b'), estado = h('small'), p = palco(c.id);
    const el = h('article.coluna', {}, h('div.cabeca', {}, a.el, h('span', {}, nome, estado),
      h('button.icone', { title: 'Abrir só este agente', ariaLabel: 'Abrir só este agente', onclick: () => mandar('ir', { tela: 'agente', id: c.id }) }, icone('expandir'))), p.el);
    return { el, mudar(d) { a.mudar(d); texto(nome, d.nome); texto(estado, d.estado); p.mudar(d); el.classList.toggle('pede', d.pedidos > 0); } };
  });
  const agente = lista($('agente'), (c) => palco(c.id));

  let ultimosPalcos = '';
  /** Diz ao C# onde cada página fica, em pixels da tela. Coluna cortada pela rolagem fica sem página. */
  function medirPalcos() {
    const d = devicePixelRatio, m = document.querySelector('main').getBoundingClientRect(), saida = [];
    if (E && !janelaAberta) {
      for (const n of document.querySelectorAll('main>section:not([hidden]) .palco')) {
        const r = n.getBoundingClientRect();
        if (!n.dataset.id || r.width < 50 || r.height < 50 || r.left < m.left - 1 || r.right > m.right + 1) continue;
        const x = Math.round(r.left * d), y = Math.round(r.top * d);
        saida.push({ id: n.dataset.id, x, y, l: Math.round(r.right * d) - x, a: Math.round(r.bottom * d) - y });
      }
    }
    const agora = JSON.stringify(saida);
    if (agora !== ultimosPalcos) { ultimosPalcos = agora; mandar('palcos', { lista: saida }); }
  }
  new ResizeObserver(medirPalcos).observe(document.querySelector('main'));
  new ResizeObserver(medirPalcos).observe($('disparo'));
  $('mural').addEventListener('scroll', () => requestAnimationFrame(medirPalcos), { passive: true });
  addEventListener('resize', medirPalcos);

  $('ferramentas').append(
    h('button.icone', { title: 'Voltar à página inicial do Muse', ariaLabel: 'Início', onclick: () => mandar('inicio', { id: E.aberto }) }, icone('casa')),
    h('button.icone', { title: 'Recarregar (Ctrl+R)', ariaLabel: 'Recarregar', onclick: () => mandar('recarregar', { id: E.aberto }) }, icone('recarregar')),
    h('button.icone', { title: 'Mais', ariaLabel: 'Mais', onclick: (e) => mandar('menuDoAgente', { id: E.aberto, ...canto(e) }) }, icone('pontos')));

  $('vazia').append(h('div.nota', {},
    h('div.bolas', { ariaHidden: 'true' }, ...['#007aff', '#ff9500', '#34c759'].map((c) => { const b = h('span'); b.style.setProperty('--c', c); return b; })),
    h('h3', {}, 'Seus agentes, uma janela só'),
    h('p', {}, 'Entre com uma conta do Muse por agente. O nome vem do próprio Muse, e cada login fica separado dos outros.'),
    h('button.cheio', { onclick: () => mandar('adicionar') }, 'Adicionar agente'),
    h('p', {}, 'App não oficial. A Meta não oferece API para o Muse, e os termos dela restringem automação e pedem uma conta por pessoa.')));

  // ---------- Mensagem para vários ----------

  const DESENHO = { enviando: 'espera', enviado: 'certo', preenchido: 'lapis', incerto: 'atencao', naoenviado: 'atencao' };
  const TINTA = { enviado: '#34c759', incerto: '#ff9500', naoenviado: '#ff9500' };
  const fichas = lista($('fichas'), (c) => {
    const i = icone('certo'), nome = h('span'), resultado = h('em');
    const el = h('button.ficha', { type: 'button', onclick: () => mandar('alternar', { id: c.id }) }, i, nome, resultado);
    return {
      el,
      mudar(d) {
        el.classList.toggle('dentro', d.dentro);
        el.setAttribute('aria-pressed', d.dentro);
        el.disabled = E.disparando;
        el.style.setProperty('--c', d.hex);
        el.style.setProperty('--t', d.entrega ? TINTA[d.entrega.tipo] ?? '#8e8e93' : d.dentro ? d.hex : '#8e8e93');
        trocarIcone(i, d.entrega ? DESENHO[d.entrega.tipo] : d.dentro ? 'certo' : 'vazio');
        texto(nome, d.nome); texto(resultado, d.entrega?.texto ?? '');
      },
    };
  });
  const campo = $('texto');
  $('enviar').append(icone('enviar'), 'Enviar');
  $('enviar').title = 'Enviar (Ctrl+Enter)';
  $('opcoes').append(icone('baixo'));
  let enviado = null, faxina = 0;
  const alvos = () => E.contas.filter((c) => c.dentro && !c.pausada).length;
  const pode = () => campo.value.trim() !== '' && alvos() > 0 && !E.disparando;
  function disparar(apertar) {
    if (!pode()) return;
    clearTimeout(faxina);
    enviado = campo.value;
    mandar('disparar', { texto: enviado, apertar });
  }
  function ajustarCampo() {
    campo.style.height = 'auto';
    campo.style.height = campo.scrollHeight + 'px';
    const n = alvos(), livre = pode();
    campo.placeholder = n === 0 ? 'Escolha ao menos um agente' : `Mensagem para ${n === 1 ? '1 agente' : `${n} agentes`}`;
    $('enviar').disabled = $('opcoes').disabled = !livre;
    $('enviar').parentElement.classList.toggle('parada', !livre);
  }
  campo.addEventListener('input', ajustarCampo);
  campo.addEventListener('keydown', (e) => { if (e.key === 'Enter' && e.ctrlKey) { e.preventDefault(); disparar(true); } });
  $('disparo').addEventListener('submit', (e) => { e.preventDefault(); disparar(true); });
  $('opcoes').onclick = (e) => {
    const r = e.currentTarget.getBoundingClientRect(), d = devicePixelRatio;
    mandar('menuDoEnvio', { x: Math.round(r.right * d), y: Math.round((r.top - 6) * d) });
  };
  /** Só limpa se todos receberam; senão a pessoa perderia o texto. */
  function aoTerminar() {
    const tipos = E.contas.filter((c) => c.entrega).map((c) => c.entrega.tipo);
    if (tipos.length && tipos.every((t) => t === 'enviado' || t === 'preenchido') && campo.value === enviado) campo.value = '';
    enviado = null;
    if (tipos.every((t) => t === 'enviado')) faxina = setTimeout(() => mandar('limparEntregas'), 8000);
  }

  // ---------- Aprovações ----------

  const haQuanto = (t) => { const s = Math.max(0, Math.round((Date.now() - t) / 1000)); return s < 60 ? `há ${s} s` : s < 3600 ? `há ${Math.floor(s / 60)} min` : `há ${Math.floor(s / 3600)} h`; };
  setInterval(() => document.querySelectorAll('time[data-desde]').forEach((t) => texto(t, haQuanto(+t.dataset.desde))), 1000);

  const semPedidos = h('div.nota');
  const pedidos = lista($('aprovacoes'), (d) => {
    const a = avatar('p34'), p = d.pedido, nome = h('b'), quando = h('time'), erro = h('p.alerta');
    quando.dataset.desde = d.desde;
    const botao = (o) => h(o.tipo === 'aprovar' && !o.sempre ? 'button.cheio' : 'button.vidro', { onclick: () => mandar('decidir', { chave: d.chave, opcao: o.rotulo }) }, o.rotulo);
    const ordem = [...p.opcoes.filter((o) => o.tipo !== 'aprovar'), ...p.opcoes.filter((o) => o.tipo === 'aprovar' && o.sempre), ...p.opcoes.filter((o) => o.tipo === 'aprovar' && !o.sempre)];
    const botoes = p.ambiguo ? [] : ordem.map((o) => ({ o, el: botao(o) }));
    const el = h('article.cartao', {}, h('div.quem', {}, a.el, nome, quando),
      h('div', {}, h('h3', {}, p.titulo), p.texto ? h('p.corpo', {}, p.texto) : null, p.cortado ? h('p.alerta', {}, 'O texto continua na conversa.') : null), erro,
      h('div.botoes', {}, h('button.simples', { onclick: () => mandar('ir', { tela: 'agente', id: d.conta }) }, 'Ver na conversa'),
        ...(p.ambiguo ? [h('span', {}, 'Há pedidos iguais. Responda na conversa.')] : botoes.map((b) => b.el))));
    return {
      el,
      mudar(n) {
        const c = E.contas.find((x) => x.id === n.conta);
        if (c) { a.mudar(c); texto(nome, c.nome); }
        texto(quando, haQuanto(n.desde));
        erro.hidden = !n.erro; texto(erro, n.erro ?? '');
        for (const b of botoes) b.el.disabled = n.ocupado || !b.o.ligado;
      },
    };
  });
  function mostrarSemPedidos() {
    if (E.pendencias.length) return semPedidos.remove();
    const cegos = E.contas.filter((c) => !c.lida).map((c) => c.nome);
    const frase = cegos.length === 0 ? 'Li a conversa aberta de cada agente. Pedidos em outras conversas do Muse não aparecem aqui.'
      : `Não consigo ler agora: ${new Intl.ListFormat('pt-BR').format(cegos)}. Abra o agente para conferir.`;
    if (semPedidos.isConnected && semPedidos.dataset.frase === frase) return;
    semPedidos.dataset.frase = frase;
    semPedidos.replaceChildren(icone('selo'), h('h3', {}, 'Nenhum pedido encontrado'), h('p', {}, frase));
    $('aprovacoes').append(semPedidos);
  }

  // ---------- Janelinhas ----------

  const fechar = () => mandar('fechar');
  const botoes = (...b) => h('div.botoes', {}, ...b);
  const JANELAS = {
    aviso: () => h('div.janela', {}, h('h2', {}, 'Central Muse'), h('p', {}, E.aviso), botoes(h('button.cheio', { onclick: fechar }, 'OK'))),
    versao: () => h('div.janela', {}, h('h2', {}, `Versão ${E.versao.nova} disponível`),
      h('p', {}, `Você usa a ${E.versao.atual}. Os logins continuam. Texto ainda não enviado numa página se perde.`),
      botoes(h('button.vidro', { onclick: fechar }, 'Depois'), h('button.cheio', { onclick: () => mandar('atualizar') }, 'Atualizar e reabrir'))),
    remover(c) {
      return h('div.janela', {}, h('h2', {}, `Remover ${c.nome}?`), h('p', {}, 'O login guardado neste PC será apagado. A conta na Meta não muda.'),
        botoes(h('button.vidro', { onclick: fechar }, 'Cancelar'), h('button.cheio.perigo', { onclick: () => mandar('remover', { id: c.id }) }, 'Remover agente')));
    },
    ajustes() {
      const chave = (nome, rotulo, ligada, livre = true) => h('label.opcao', {}, rotulo, h('input', { type: 'checkbox', checked: ligada, disabled: !livre, onchange: (e) => mandar('ajuste', { chave: nome, valor: e.target.checked }) }));
      return h('div.janela', {}, h('h2', {}, 'Ajustes'), chave('leitura', 'Ler status e pedidos de aprovação', E.ajustes.leitura),
        chave('avisos', 'Avisar quando um agente pedir aprovação', E.ajustes.avisos, E.ajustes.leitura),
        h('small', {}, 'A leitura olha só a página aberta de cada agente, neste PC. Desligada, o app vira um painel com as páginas oficiais lado a lado.'),
        h('small', {}, 'App não oficial. Os termos da Meta restringem acesso automatizado e pedem uma conta por pessoa. O uso com várias contas é por sua conta e risco.'),
        botoes(h('button.cheio', { onclick: fechar }, 'Pronto')));
    },
    cor(c) {
      let cor = c.cor;
      const a = avatar('p64'), propria = h('span'), livre = h('input', { type: 'color', value: c.hex.toLowerCase(), ariaLabel: 'Outra cor', oninput: (e) => { cor = e.target.value.toUpperCase(); mostrar(); } });
      const paleta = h('div.paleta', {}, ...E.cores.map((x) => { const b = h('button', { title: x.rotulo, ariaLabel: x.rotulo, onclick: () => { cor = x.nome; mostrar(); } }); b.style.setProperty('--c', x.hex); b.dataset.cor = x.nome; return b; }));
      function mostrar() {
        a.mudar({ ...c, ponto: 'verde', pausada: false, hex: cor.startsWith('#') ? cor : E.cores.find((x) => x.nome === cor)?.hex ?? c.hex });
        for (const b of paleta.children) { const e = b.dataset.cor === cor; b.textContent = e ? '✓' : ''; b.setAttribute('aria-pressed', e); }
        texto(propria, cor.startsWith('#') ? `Cor própria ${cor}` : 'Outra cor');
      }
      mostrar();
      return h('div.janela.centro', {}, a.el, h('h2', {}, c.nome), paleta, h('label.livre', {}, propria, livre),
        botoes(h('button.vidro', { onclick: fechar }, 'Cancelar'), h('button.cheio', { onclick: () => mandar('cor', { id: c.id, cor }) }, 'Salvar')));
    },
  };

  function mostrarJanela() {
    const conta = E.contas.find((c) => c.id === E.modal?.id);
    const qual = E.aviso ? 'aviso' : E.versao.perguntando && E.versao.nova ? 'versao' : E.modal && (E.modal.tipo === 'ajustes' || conta) ? E.modal.tipo : '';
    const chave = qual && JSON.stringify([qual, E.aviso, E.versao.nova, qual === 'ajustes' ? E.ajustes : 0, conta?.id]);
    if (chave === janelaAberta) return;
    const antes = janelaAberta;
    janelaAberta = chave;
    $('veu').hidden = !qual;
    $('veu').replaceChildren(...(qual ? [JANELAS[qual](conta)] : []));
    if (!qual) return;
    const j = $('veu').firstChild;
    j.setAttribute('role', 'dialog'); j.setAttribute('aria-modal', 'true'); j.tabIndex = -1;
    if (!antes) j.focus();
  }
  addEventListener('keydown', (e) => {
    if (!janelaAberta) return;
    if (e.key === 'Escape') fechar();
    if (e.key === 'Enter' && document.activeElement === $('veu').firstChild) $('veu').querySelector('.botoes .cheio:not(.perigo)')?.click();
    if (e.key === 'Tab') {
      // O foco não sai da janelinha.
      const f = [...$('veu').querySelectorAll('button,input')].filter((x) => !x.disabled), i = f.indexOf(document.activeElement);
      e.preventDefault();
      f[(i + (e.shiftKey ? -1 : 1) + f.length) % f.length]?.focus();
    }
  });

  // ---------- Desenho ----------

  function desenhar(novo) {
    const antes = E;
    E = novo;
    const vazia = E.contas.length === 0, tela = vazia ? 'vazia' : E.tela, aberto = E.contas.find((c) => c.id === E.aberto);
    lugarMural(0); lugarPedidos(E.pendencias.length);
    agentes(E.contas, (c) => c.id);
    for (const s of ['mural', 'agente', 'aprovacoes', 'vazia']) $(s).hidden = s !== tela;
    $('disparo').hidden = tela !== 'mural';
    $('ferramentas').hidden = tela !== 'agente';
    $('topo').hidden = vazia;
    const n = E.pendencias.length;
    texto($('titulo'), tela === 'agente' ? aberto?.nome ?? '' : tela === 'aprovacoes' ? 'Aprovações' : 'Todos os agentes');
    texto($('subtitulo'), tela === 'agente' ? aberto?.estado ?? '' : tela === 'aprovacoes' ? (n ? (n === 1 ? '1 pedido' : `${n} pedidos`) : '') : E.contas.length === 1 ? '1 agente' : `${E.contas.length} agentes`);
    if (tela === 'mural') { mural(E.contas, (c) => c.id); fichas(E.contas.filter((c) => !c.pausada), (c) => c.id); }
    if (tela === 'agente') agente(aberto ? [aberto] : [], (c) => c.id);
    if (tela === 'aprovacoes') { pedidos(E.pendencias, (p) => p.chave); mostrarSemPedidos(); }
    $('versao').hidden = !E.versao.nova;
    $('versao').disabled = E.versao.ocupado;
    texto(rotuloDaVersao, E.versao.ocupado ? 'Atualizando…' : `Atualizar para ${E.versao.nova}`);
    if (antes?.disparando && !E.disparando) aoTerminar();
    ajustarCampo();
    mostrarJanela();
    medirPalcos();
    if (E.foco !== (antes?.foco ?? 0) && tela === 'mural') campo.focus();
  }

  app.addEventListener('message', (e) => {
    if (e.data.tipo === 'estado') desenhar(e.data);
    if (e.data.tipo === 'preencher') disparar(false);
  });
  mandar('pronto');
})();
