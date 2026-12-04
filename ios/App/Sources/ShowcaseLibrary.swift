import Foundation

/// One language's fictional library for `--showcase`, the same as Showcase.kt in the Android app.
/// Times, speakers, and structure are the same in every language. English is what the README pictures use; the other
/// languages exist for the store screenshots (docs/store), so a person reading the Japanese listing sees a Japanese
/// meeting, not an English one under Japanese menus. Every person, company, and number here is invented.
struct ShowcaseLibrary {
    let language: String
    let folders: [String]
    let people: [String]
    /// The meeting everything opens: its title, then the five others, newest first.
    let titles: [String]
    let lines: [String]
    let note: String
    let sections: [String]
    let keyPoints: [String]
    let decisions: [String]
    let tasks: [String]
    let dues: [String]
    /// What the scripted model answers to "What decisions were made?", citing the transcript's lines 7 and 10.
    let answer: String
    /// The finished chat the store pictures show: the question, and its answer with its two sources.
    let question: String
    let chatAnswer: String

    /// The app's language, such as "ja". Anything without a library of its own gets English.
    static var current: ShowcaseLibrary {
        let language = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) }
        return [japanese, portuguese, spanish].first { $0.language == language } ?? english
    }

    static let english = ShowcaseLibrary(
        language: "en",
        folders: ["Marketing", "Clients"],
        people: ["Ana Ribeiro", "Kenji Sato", "Sofía Morales"],
        titles: [
            "Spring campaign kickoff", "Interview with Harbor Bikes", "Weekly design sync", "Budget review",
            "1:1 with Kenji", "Partner call: Bluefin Studio",
        ],
        lines: [
            "Thanks for joining. Let's lock the plan for the spring campaign today.",
            "I shared the draft. The main idea is short videos first, then email.",
            "Customers asked for real stories, so I'd lead with two customer videos.",
            "Agreed. What does that do to the budget?",
            "Video takes about forty percent. We can drop the print ads to cover it.",
            "Print brought almost no sign-ups last year, so I'm fine with that.",
            "Then it's decided: no print, and the budget moves to video.",
            "I can have the first script ready by Friday.",
            "I'll ask Harbor Bikes if they want to be the first story.",
            "Great. Launch date stays March 3. Let's review progress next Tuesday.",
        ],
        note: "Budget agreed",
        sections: ["Key points", "Decisions", "Action items"],
        keyPoints: [
            "The campaign leads with short customer videos, then email.",
            "Customers asked for real stories in the last survey.",
            "Print ads brought almost no sign-ups last year.",
        ],
        decisions: ["No print ads. Their budget moves to video.", "Launch stays on March 3."],
        tasks: ["First video script", "Invite Harbor Bikes as the first story", "Progress review"],
        dues: ["Friday", "Tuesday"],
        answer: "Two decisions: the print ads are dropped and their budget moves to video [7], "
            + "and the launch stays on March 3 [10].",
        question: "What decisions were made?",
        chatAnswer: "Two decisions: the print ads are dropped and their budget moves to video [1], "
            + "and the launch stays on March 3 [2].",
    )

    static let japanese = ShowcaseLibrary(
        language: "ja",
        folders: ["マーケティング", "取引先"],
        people: ["佐藤 健二", "田中 美咲", "山本 彩"],
        titles: [
            "春キャンペーン キックオフ", "ハーバーバイク様 ヒアリング", "週次デザイン定例", "予算レビュー",
            "健二さんと1on1", "ブルーフィン・スタジオ様 打ち合わせ",
        ],
        lines: [
            "お集まりいただきありがとうございます。今日は春キャンペーンの計画を固めましょう。",
            "ドラフトを共有しました。まず短い動画、そのあとにメールという流れです。",
            "お客様から実際の事例を求める声が多いので、お客様の動画2本から始めたいです。",
            "賛成です。予算への影響はどうなりますか？",
            "動画で約4割を使います。紙の広告をやめれば賄えます。",
            "紙の広告は昨年ほとんど登録につながらなかったので、それで問題ありません。",
            "では決定です。紙の広告はやめて、予算は動画に回します。",
            "最初の台本は金曜日までに用意できます。",
            "ハーバーバイク様に最初の事例をお願いできるか聞いてみます。",
            "いいですね。公開日は3月3日のままで、来週火曜日に進捗を確認しましょう。",
        ],
        note: "予算合意",
        sections: ["要点", "決定事項", "アクションアイテム"],
        keyPoints: [
            "キャンペーンはお客様の短い動画から始め、そのあとメールを送る。",
            "直近のアンケートで、お客様は実際の事例を求めていた。",
            "紙の広告は昨年ほとんど登録につながらなかった。",
        ],
        decisions: ["紙の広告はやめ、その予算を動画に回す。", "公開日は3月3日のまま。"],
        tasks: ["最初の動画の台本", "ハーバーバイク様に最初の事例を依頼", "進捗確認"],
        dues: ["金曜日", "火曜日"],
        answer: "決定は2つです。紙の広告をやめて予算を動画に回すこと [7]、そして公開日を3月3日のままにすることです [10]。",
        question: "どんな決定がありましたか？",
        chatAnswer: "決定は2つです。紙の広告をやめて予算を動画に回すこと [1]、そして公開日を3月3日のままにすることです [2]。",
    )

    static let portuguese = ShowcaseLibrary(
        language: "pt",
        folders: ["Marketing", "Clientes"],
        people: ["Ana Ribeiro", "Lucas Almeida", "Beatriz Costa"],
        titles: [
            "Kickoff da campanha de primavera", "Entrevista com a Harbor Bikes", "Alinhamento semanal de design",
            "Revisão do orçamento", "1:1 com o Lucas", "Call com parceiro: Bluefin Studio",
        ],
        lines: [
            "Obrigada por virem. Vamos fechar hoje o plano da campanha de primavera.",
            "Compartilhei o rascunho. A ideia é começar com vídeos curtos e depois e-mail.",
            "Os clientes pediram histórias reais, então eu abriria com dois vídeos de clientes.",
            "Concordo. Como isso afeta o orçamento?",
            "O vídeo leva uns quarenta por cento. Dá para cortar os anúncios impressos para cobrir.",
            "O impresso quase não trouxe cadastros no ano passado, então por mim tudo bem.",
            "Então está decidido: nada de impresso, e a verba vai para vídeo.",
            "Consigo entregar o primeiro roteiro até sexta.",
            "Vou perguntar à Harbor Bikes se querem ser a primeira história.",
            "Ótimo. O lançamento continua em 3 de março. Revisamos o andamento na terça.",
        ],
        note: "Orçamento fechado",
        sections: ["Pontos principais", "Decisões", "Próximos passos"],
        keyPoints: [
            "A campanha começa com vídeos curtos de clientes, depois e-mail.",
            "Os clientes pediram histórias reais na última pesquisa.",
            "Os anúncios impressos quase não trouxeram cadastros no ano passado.",
        ],
        decisions: ["Sem anúncios impressos. A verba vai para vídeo.", "O lançamento continua em 3 de março."],
        tasks: [
            "Roteiro do primeiro vídeo",
            "Convidar a Harbor Bikes para a primeira história",
            "Revisão do andamento",
        ],
        dues: ["Sexta", "Terça"],
        answer: "Duas decisões: os anúncios impressos saem e a verba vai para vídeo [7], "
            + "e o lançamento continua em 3 de março [10].",
        question: "Quais decisões foram tomadas?",
        chatAnswer: "Duas decisões: os anúncios impressos saem e a verba vai para vídeo [1], "
            + "e o lançamento continua em 3 de março [2].",
    )

    static let spanish = ShowcaseLibrary(
        language: "es",
        folders: ["Marketing", "Clientes"],
        people: ["Sofía Morales", "Diego Herrera", "Lucía Navarro"],
        titles: [
            "Arranque de la campaña de primavera", "Entrevista con Harbor Bikes", "Reunión semanal de diseño",
            "Revisión del presupuesto", "1:1 con Diego", "Llamada con socio: Bluefin Studio",
        ],
        lines: [
            "Gracias por venir. Hoy cerramos el plan de la campaña de primavera.",
            "Compartí el borrador. La idea es empezar con videos cortos y luego correo.",
            "Los clientes pidieron historias reales, así que abriría con dos videos de clientes.",
            "De acuerdo. ¿Cómo afecta eso al presupuesto?",
            "El video se lleva un cuarenta por ciento. Podemos quitar los anuncios impresos para cubrirlo.",
            "Lo impreso casi no trajo registros el año pasado, así que me parece bien.",
            "Entonces está decidido: nada de impresos, y el presupuesto pasa a video.",
            "Puedo tener el primer guion listo para el viernes.",
            "Le preguntaré a Harbor Bikes si quieren ser la primera historia.",
            "Perfecto. El lanzamiento sigue el 3 de marzo. Revisamos el avance el martes.",
        ],
        note: "Presupuesto acordado",
        sections: ["Puntos clave", "Decisiones", "Tareas"],
        keyPoints: [
            "La campaña empieza con videos cortos de clientes y luego correo.",
            "Los clientes pidieron historias reales en la última encuesta.",
            "Los anuncios impresos casi no trajeron registros el año pasado.",
        ],
        decisions: ["Sin anuncios impresos. Su presupuesto pasa a video.", "El lanzamiento sigue el 3 de marzo."],
        tasks: ["Guion del primer video", "Invitar a Harbor Bikes como primera historia", "Revisión del avance"],
        dues: ["Viernes", "Martes"],
        answer: "Dos decisiones: se quitan los anuncios impresos y su presupuesto pasa a video [7], "
            + "y el lanzamiento sigue el 3 de marzo [10].",
        question: "¿Qué decisiones se tomaron?",
        chatAnswer: "Dos decisiones: se quitan los anuncios impresos y su presupuesto pasa a video [1], "
            + "y el lanzamiento sigue el 3 de marzo [2].",
    )
}
