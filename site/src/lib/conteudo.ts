/** Todo o conteúdo institucional do site. Para mudar um texto, mude aqui. */

export const IGREJA = {
  nome: "Comunidade Proclamai",
  nomeCompleto: "Comunidade Evangélica Proclamai",
  subtitulo: "Uma igreja para viver a fé, crescer em comunhão e proclamar o Evangelho.",
  descricao:
    "Somos uma comunidade cristã comprometida com a Palavra de Deus, com o cuidado das pessoas e com a proclamação do Evangelho por meio da comunhão, do ensino e da missão.",
  rodape: "Uma igreja cristã comprometida com a proclamação do Evangelho, o cuidado com pessoas e a formação de discípulos.",
  endereco: "Rua Maria da Glória Berenguer, 150",
  bairro: "Cruz de Rebouças, Igarassu, PE",
  telefone: "(81) 98235-3530",
  whatsapp: "5581982353530",
  email: "ministerioproclamai7@gmail.com",
  mapa: "https://www.google.com/maps/embed?pb=!1m18!1m12!1m3!1d3952.2410326276627!2d-34.90970572523323!3d-7.869827892152303!2m3!1f0!2f0!3f0!3m2!1i1024!2i768!4f13.1!3m3!1m2!1s0x7ab15539a4c19e1%3A0xea88a78f6cb4240!2sComunidade%20Evang%C3%A9lica%20Proclamai!5e0!3m2!1spt-BR!2sbr!4v1756760603605!5m2!1spt-BR!2sbr",
};

export const ROTA_IGREJA = `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(`${IGREJA.nomeCompleto}, ${IGREJA.endereco}, Igarassu, PE`)}`;
export const linkMapa = (endereco: string) => `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(endereco)}`;
export const linkWhatsapp = (texto?: string) => `https://wa.me/${IGREJA.whatsapp}${texto ? `?text=${encodeURIComponent(texto)}` : ""}`;

export const CULTOS = [
  { dia: "Sexta", hora: "18h", nome: "Culto de Oração", semana: 5, inicio: 18 },
  { dia: "Domingo", hora: "17h", nome: "Culto de Celebração", semana: 0, inicio: 17 },
];

export const YOUTUBE = "https://www.youtube.com/@ComunidadeProclamai";
export const PODCAST = { id: "7pZ3r58opHZMSe8rP2R9ii", url: "https://open.spotify.com/show/7pZ3r58opHZMSe8rP2R9ii" };
/** Listas que a igreja já mantém no canal do YouTube. */
export const SERIES = [
  { id: "PL77mcL0xcDagBMBl9pCaS0_KT7USB6Fbk", nome: "Pr. Adriano Silva" },
  { id: "PL77mcL0xcDahwDS1kBcgxLOHTqLbk6uqj", nome: "Pra. Elis Silva" },
  { id: "PL77mcL0xcDajk0u50mENAM3LGueoRYdCn", nome: "Pra. Érika Santana" },
  { id: "PL77mcL0xcDaioZ68fD-PM2hGD1gxIga3M", nome: "Renato Farias" },
  { id: "PL77mcL0xcDahn4exrXg1LYbORrzqcyzjC", nome: "Dra. Adna Gomes" },
  { id: "PL77mcL0xcDain6FnAPAWGIJRy3HjvO9hx", nome: "Devocional" },
  { id: "PL77mcL0xcDah0AH-K4C4gmBGmSjUfN8IN", nome: "Série Bem-aventuranças" },
  { id: "PL77mcL0xcDajuEZ76ZuSjsddu_s38ZYvZ", nome: "Série Reino dos Céus" },
];

export const REDES = [
  { nome: "Instagram", icone: "instagram", url: "https://www.instagram.com/comunidade_proclamai/" },
  { nome: "YouTube", icone: "youtube", url: YOUTUBE },
  { nome: "Spotify", icone: "spotify", url: PODCAST.url },
  { nome: "Facebook", icone: "facebook", url: "https://www.facebook.com/comunidadeproclamai" },
  { nome: "WhatsApp", icone: "whatsapp", url: linkWhatsapp() },
] as const;

export const MENU_IGREJA = [
  { href: "/sobre", nome: "Sobre a Comunidade" },
  { href: "/pastores", nome: "Pastores" },
  { href: "/contribuicoes", nome: "Contribuições" },
];
export const MENU_PARTICIPE = [
  { href: "/setores", nome: "Setores" },
  { href: "/arcas", nome: "Arcas" },
  { href: "/ensinai", nome: "Ensinai" },
  { href: "/projetos", nome: "Projetos" },
];
export const VISITA = { href: "/visita", nome: "Planeje sua visita" };
export const GESTAO = { href: "/360", nome: "Proclamai360" };
export const MENU = [
  { href: "/ministracoes", nome: "Ministrações" },
  { href: "/eventos", nome: "Agenda" },
  { href: "/leitura", nome: "Leitura Bíblica" },
  { href: "/fale_conosco", nome: "Fale Conosco" },
];

export const QUEM_SOMOS =
  "A Comunidade Evangélica Proclamai é uma igreja cristã comprometida com a proclamação do Evangelho de Jesus Cristo, o cuidado com pessoas e a transformação de vidas por meio do amor, da fé e do serviço.";

export const HISTORIA = [
  {
    marco: "1998",
    texto: "A Comunidade Proclamai nasceu no coração de Deus em 1998, sendo revelada à pastora Érika como palavra profética em Salvador.",
  },
  {
    marco: "2016",
    texto:
      "No dia 18 de novembro de 2016, esse chamado se concretizou com a fundação oficial da congregação, iniciada pela pastora Érika Santana e uma equipe pastoral de 10 irmãos.",
  },
  {
    marco: "Desde então",
    texto:
      "A Proclamai tem caminhado com pilares apostólico, profético, missionário e libertador, vivendo a missão de amar com excelência, resgatar e cuidar de vidas, ensinar a servir, adorar ao Senhor e proclamar o amor de Deus às nações.",
  },
  {
    marco: "Hoje",
    texto: "A Proclamai segue firme, formando discípulos e líderes, acolhendo vidas e levando a mensagem de Cristo com amor e compaixão.",
  },
];
export const HISTORIA_PDF = "https://drive.google.com/file/d/1axclyeTWEMNEXBpDcgHD8WMpcceSKO9Y/view?usp=drive_link";

export const PRINCIPIOS = [
  {
    nome: "Missão",
    texto: "Amar com excelência, resgatar e cuidar de vidas, ensinar pessoas a servir e adorar a Deus, proclamando o amor de Deus a todas as nações.",
  },
  {
    nome: "Visão",
    texto: "Ser uma comunidade cristã relevante e saudável, comprometida com a formação de discípulos e líderes que impactam vidas, cidades e nações.",
  },
  {
    nome: "Valores",
    texto: "Fundamentados na Palavra de Deus, vivemos obediência, submissão, ensino, discipulado e o envio para proclamar o evangelho às nações.",
  },
];

export const PASTORES = [
  {
    nome: "Pastora Érika Santana",
    foto: "/fotos/erika.webp",
    foco: "70% 30%",
    consagracao: "Consagrada em 18 de novembro de 2016",
    texto:
      "Fundadora da Comunidade Proclamai, recebeu o chamado ministerial em 1998 como palavra profética. Atua com liderança apostólica, profética e pastoral, dedicada ao cuidado de vidas, formação de discípulos e proclamação do Evangelho.",
  },
  {
    nome: "Pastor Adriano Silva",
    foto: "/fotos/adriano.webp",
    foco: "56% 20%",
    consagracao: "Consagrado em 16 de março de 2019",
    texto:
      "Atua com dedicação ao ensino da Palavra e à formação de líderes. Seu ministério é marcado pelo serviço, compromisso com o Reino de Deus e apoio pastoral à comunidade.",
  },
  {
    nome: "Pastora Elis Elane",
    foto: "/fotos/elis.webp",
    foco: "52% 30%",
    consagracao: "Consagrada em 15 de agosto de 2021",
    texto:
      "Desenvolve seu ministério com sensibilidade pastoral, cuidado com pessoas e discipulado. Atua no fortalecimento espiritual da comunidade e no apoio às famílias.",
  },
];

export const SETORES = [
  { id: "semeai", nome: "Semeai", texto: "Desenvolve e coordena as atividades evangelísticas da Proclamai, promovendo ações como Noite dos Corações, Igreja Sem Paredes e outras iniciativas missionárias." },
  { id: "consolidacao", nome: "Consolidação", texto: "Responsável pelo acolhimento de visitantes e novos membros, apresentando a visão da igreja e fortalecendo a integração da comunidade." },
  { id: "libertai", nome: "Libertai", texto: "Atua no processo de cura e libertação por meio de aconselhamento individual e em grupo." },
  { id: "midia", nome: "Promídia", texto: "Responsável pela comunicação externa da Proclamai, atuando antes, durante e após os cultos." },
  { id: "teens", nome: "Teens", texto: "Desenvolve atividades voltadas para os jovens, promovendo crescimento espiritual e engajamento." },
  { id: "proclamarte", nome: "Proclamarte", texto: "Utiliza dança e teatro como ferramentas para ministrar o evangelho por meio da expressão artística." },
  { id: "diaconato", nome: "Diaconato", texto: "Responsável pela organização interna da igreja, acolhimento dos membros e apoio nas atividades." },
  { id: "ensinai", nome: "Ensinai", texto: "Coordena o sistema de ensino bíblico da Proclamai, incluindo a Rota Proclamai." },
  { id: "adorai", nome: "Adorai", texto: "Conduz o louvor e a adoração da igreja, promovendo edificação espiritual." },
  { id: "clamai", nome: "Clamai", texto: "Promove encontros de oração e sustenta espiritualmente todos os ministérios." },
  { id: "amai", nome: "Amai", texto: "Desenvolve atividades voltadas às famílias, fortalecendo relacionamentos." },
  { id: "kids", nome: "Kids", texto: "Responsável pelo acolhimento das crianças, com ensino bíblico e atividades direcionadas." },
];

export const ARCAS: { id: string; nome: string; cor: string; endereco?: string; complemento?: string; texto?: string }[] = [
  { id: "amando", nome: "Amando Com Excelência", cor: "#5a14ea", endereco: "Rua José Almérico de Almeida, 383, Macaxeira, Recife", complemento: "Residencial Cidade Recife, apto 102, bl. T" },
  { id: "comecos", nome: "Novos Começos", cor: "#960018", endereco: "Rua Israel, 10 A, Loteamento Agamenom, Igarassu", complemento: "Residencial Edson Zille" },
  { id: "pao", nome: "Pão e Vinho", cor: "#6c0d38", endereco: "Rua João Cavalcanti, 395, Cruz de Rebouças, Igarassu" },
  { id: "sinai", nome: "Monte Sinai", cor: "#b8501a", endereco: "Rua Sabiá Una, 325, Loteamento Viana e Moura, Igarassu" },
  { id: "arvore", nome: "Árvore da Vida", cor: "#143c02", endereco: "Rua Piedade, 29, Loteamento Agamenom, Igarassu" },
  { id: "videira", nome: "Videira Viva", cor: "#8a00b8", texto: "Arca para os líderes de arca." },
];

export const PROJETOS = [
  { id: "ctep", nome: "CTEP", texto: "Centro de Treinamento e Ensino Proclamai: capacitando líderes para o Reino.", url: "https://drive.google.com/file/d/1UYPxvf7TH2-XeRDXkPbotro-XZaqeJzt/view?usp=drive_link", acao: "Ver a apresentação" },
  { id: "ic", nome: "Instituto Compaixão", texto: "Braço social da nossa comunidade, servindo ao próximo e transformando realidades.", url: "https://www.instagram.com/institutocompaixao1/", acao: "Ver no Instagram" },
];

export const PIX_IGREJA = [
  { tipo: "Pix", chave: "ministerioproclamai7@gmail.com" },
  { tipo: "CNPJ", chave: "29.967.613/0001-84" },
];
export const PIX_PROJETOS = [
  { nome: "Semeai", tipo: "CNPJ", chave: "29.708.669/0001-14" },
  { nome: "CTEP", tipo: "Pix", chave: "projetocompaixao9@email.com" },
  { nome: "Instituto Compaixão", tipo: "Pix", chave: "81.98235-3530" },
];
