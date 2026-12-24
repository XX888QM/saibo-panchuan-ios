import SwiftUI

struct CollectionTrait {
    let label: String
    let value: String
}

struct CollectionTerm: Equatable {
    let word: String
    let plain: String
}

struct CollectionProfile {
    let category: String
    let traits: [CollectionTrait]
    let terms: [CollectionTerm]
    let careNote: String
    let practice: String
    let colorJourney: String
}

struct Remark: Equatable {
    let line: String
    let plain: String
}

struct PatinaVoice {
    let stages: [Remark]
    let sayings: [Remark]

    init(stages: KeyValuePairs<String, String>, sayings: KeyValuePairs<String, String>) {
        self.stages = stages.map { Remark(line: $0.key, plain: $0.value) }
        self.sayings = sayings.map { Remark(line: $0.key, plain: $0.value) }
    }
}

extension Item {
    func profile(_ material: BeadMaterial) -> CollectionProfile {
        guard self == .sandalwood else { return collectionProfile }
        switch material {
        case .sandalwood: return collectionProfile
        case .amber:
            return CollectionProfile(category: "有机宝石手串 · 蜜蜡",
                traits: [.init(label: "颜色", value: "鸡油黄到老蜜橙"), .init(label: "质地", value: "不透光，带云絮")],
                terms: material.terms,
                careNote: "蜜蜡看颜色正不正、云絮自不自然。它软又怕热，别跟硬珠子放一起，离火和热水远一点。",
                practice: "一种常见盘法：手洗净擦干，一颗一颗慢慢捻，不用使劲，手温就够了。",
                colorJourney: "嫩黄先转蜜黄，再往橙里走，亮光是贴着皮长出来的。")
        case .agarwood:
            return CollectionProfile(category: "香木手串 · 沉香",
                traits: [.init(label: "颜色", value: "褐底黑油线"), .init(label: "质地", value: "木轻油润")],
                terms: material.terms,
                careNote: "沉香看油线多不多、顺不顺。它怕水怕洗涤剂，不戴的时候收进密封袋。",
                practice: "一种常见盘法：干手轻轻捻，盘一会儿歇一会儿，别拿油去抹。",
                colorJourney: "浅褐慢慢变深褐，油线越来越清楚，最后乌润有光。")
        case .turquoise:
            return CollectionProfile(category: "玉石手串 · 绿松石",
                traits: [.init(label: "颜色", value: "天青带绿"), .init(label: "纹路", value: "黑褐铁线")],
                terms: material.terms,
                careNote: "绿松石看颜色匀不匀、石头密不密，铁线好不好看各有所爱。它怕油怕汗，也怕磕。",
                practice: "一种常见盘法：手擦干净再盘，轻轻捻，出汗多的时候先歇着。",
                colorJourney: "天蓝慢慢往绿里走，铁线不变色，面上起一层柔光。")
        }
    }

    var collectionProfile: CollectionProfile {
        switch self {
        case .walnut:
            CollectionProfile(category: "麻核桃 · 狮子头",
                traits: [.init(label: "桩型", value: "圆肩矮桩"), .init(label: "纹路", value: "舒展深纹"),
                         .init(label: "配对", value: "大小相近，各有纹理"), .init(label: "皮质", value: "干净完整")],
                terms: [.init(word: "尖", plain: "顶上那个小尖，盘的时候最怕磕。"),
                        .init(word: "边", plain: "两瓣合起来的那道棱，绕着核桃一整圈。"),
                        .init(word: "肚", plain: "中间鼓的地方，手摸得最多，最先变色。"),
                        .init(word: "底", plain: "跟尖对着的那一头，平一点才立得住。"),
                        .init(word: "沟", plain: "纹路之间凹下去的地方，灰最爱藏这里。")],
                careNote: "狮子头、虎头、官帽、公子帽说的是样子，没有高低。看皮质、纹路、桩型，再看两颗像不像，就摸清这一对的脾气了。",
                practice: "一种常见盘法：两颗在掌心里对着转，轻挨不硬磕，转一阵换个方向。",
                colorJourney: "白茬先转黄，再起包浆，棕里慢慢泛红，最后才挂瓷。")
        case .sandalwood:
            CollectionProfile(category: "木质手串 · 小叶紫檀",
                traits: [.init(label: "木纹", value: "细密牛毛纹"), .init(label: "星点", value: "素净少星"),
                         .init(label: "珠形", value: "圆珠顺纹"), .init(label: "底色", value: "温暖紫红")],
                terms: BeadMaterial.sandalwood.terms,
                careNote: "金星、牛毛纹、瘤纹说的是不同长相，没有高低。先看木头细不细、珠子圆不圆，再看整串顺不顺眼。",
                practice: "一种常见盘法：新珠先用棉布或棉手套盘上一两周，再洗净擦干手，一颗一颗慢慢捻。",
                colorJourney: "橙红先沉成紫红，再往深紫走，木纹越盘越清楚。")
        case .olivePit:
            CollectionProfile(category: "籽核手串 · 橄榄素核",
                traits: [.init(label: "核形", value: "中间鼓，两头收尖"), .init(label: "纹路", value: "顺身细纹"),
                         .init(label: "配串", value: "大小匀称"), .init(label: "核质", value: "厚实完整")],
                terms: [.init(word: "核尖", plain: "两头收尖的地方，薄，怕磕。"),
                        .init(word: "核肚", plain: "中间最鼓的一圈，手摸得多，先变色。"),
                        .init(word: "细纹", plain: "顺着核身走的细纹，素核就看它。"),
                        .init(word: "孔口", plain: "穿绳的眼，边上光滑才不磨绳子。")],
                careNote: "素核不雕花，看的是核本身的形和细纹。它怕干怕晒，盘完收进袋子里。",
                practice: "一种常见盘法：一颗一颗捻过去，边捻边转，别老摸一面。",
                colorJourney: "浅黄转橙，橙里透红，鼓处先深，细缝里慢慢跟上。")
        case .bodhi:
            CollectionProfile(category: "籽类手串 · 星月菩提",
                traits: [.init(label: "星点", value: "疏密自然"), .init(label: "月眼", value: "清晰可见"),
                         .init(label: "底色", value: "素白微暖"), .init(label: "珠形", value: "圆润规整")],
                terms: [.init(word: "星", plain: "珠面上的小黑点，有疏有密。"),
                        .init(word: "月", plain: "那个浅浅的圆窝，每颗都有一个。"),
                        .init(word: "顺白", plain: "黑点细匀、底子发白的，行里叫顺白。"),
                        .init(word: "开片", plain: "日子久了，珠面自己长出来的细裂纹。")],
                careNote: "星月看籽密不密实、星点匀不匀。顺白、阴皮、干磨说的是颜色或做法，没有高低。",
                practice: "一种常见盘法：先用干净的干手盘，等珠面亮了，再放开了盘。",
                colorJourney: "白底先亮出瓷光，再泛黄，转成蜜色，日子久了开出细片。")
        case .vajra:
            CollectionProfile(category: "籽类手串 · 金刚菩提",
                traits: [.init(label: "纹路", value: "沟壑分明"), .init(label: "瓣线", value: "自然分瓣"),
                         .init(label: "配串", value: "颗粒相称"), .init(label: "底色", value: "浅棕暖籽")],
                terms: [.init(word: "瓣", plain: "从顶上看，几道线把籽分成几瓣。"),
                        .init(word: "肉", plain: "沟和沟之间鼓起来的地方，行里叫肉。"),
                        .init(word: "刺", plain: "肉上的小尖，刚上手有点扎。"),
                        .init(word: "沟底", plain: "最深的地方，手摸不到，要靠刷子。")],
                careNote: "瓣数和纹路是长相，没有高低。大小相近、纹理相近，戴着就顺眼。",
                practice: "一种常见盘法：先用硬毛刷把沟里刷净，再上手盘，盘一阵刷一阵。",
                colorJourney: "浅棕先刷匀，再泛红，尖上先深，沟里慢慢跟上。")
        case .hulu:
            CollectionProfile(category: "掌中把件 · 文玩葫芦",
                traits: [.init(label: "形制", value: "两肚一腰"), .init(label: "表皮", value: "细腻素皮"),
                         .init(label: "龙头", value: "短柄自然弯"), .init(label: "底色", value: "浅黄")],
                terms: [.init(word: "龙头", plain: "顶上那截小柄，细，别磕着。"),
                        .init(word: "腰", plain: "中间收进去的地方，手不好进，颜色最慢。"),
                        .init(word: "肚", plain: "上下两个圆鼓的地方，手摸得多，先红。"),
                        .init(word: "脐", plain: "底下那个小圆点，是开花的地方留下的。")],
                careNote: "手捻葫芦看上下肚的比例、腰身和皮面。天生有点歪，也是它的样子。",
                practice: "一种常见盘法：握在手心上下捻，腰上多转两下，手汗大就先擦手。",
                colorJourney: "皮面先滑先亮，颜色再从浅黄慢慢走到枣红。")
        case .woodenFish:
            CollectionProfile(category: "静心器物 · 木鱼",
                traits: [.init(label: "器形", value: "圆腹鱼纹"), .init(label: "木色", value: "沉稳红褐"),
                         .init(label: "音色", value: "三种木音可选"), .init(label: "节奏", value: "一槌一静")],
                terms: [.init(word: "鱼口", plain: "身上那道长口子，声音从这里出来。"),
                        .init(word: "膛", plain: "肚里掏空的地方，膛大声音就低。"),
                        .init(word: "槌头", plain: "槌子圆的那一头，落下就让它弹起来。"),
                        .init(word: "槌点", plain: "常敲的那一块，日子久了会发亮。")],
                careNote: "木鱼重在声音和节奏，轻重快慢都随你。敲久了，落槌的地方会磨出润光。",
                practice: "一种常见敲法：手腕放松，槌头落下就弹起，快慢跟着呼吸走。",
                colorJourney: "槌点先亮，木色再一点点转深。")
        }
    }

    func voice(_ material: BeadMaterial) -> PatinaVoice {
        switch self {
        case .walnut:
            PatinaVoice(stages: [
                "白茬新核": "刚开始盘，皮色浅，摸着还有点涩。",
                "吃进手汗": "手上的油汗进了皮，颜色开始动了。",
                "皮色转黄": "浅皮慢慢变成暖黄，这是头一道色。",
                "颜色走匀": "深一块浅一块的地方，慢慢接上了。",
                "薄浆初起": "表面有了一层薄薄的润光，这就是包浆。",
                "包浆渐厚": "那层润光厚起来了，摸着滑，不发黏。",
                "棕里泛红": "黄棕色里透出红来了，这一步要靠日子。",
                "开始挂瓷": "包浆盘硬了，亮得像瓷器的釉面。",
                "瓷光匀亮": "通身都有瓷一样的亮，转起来光跟着走。",
                "枣红透润": "红得像熟透的枣，光是从里头透出来的。",
            ], sayings: [
                "文盘不武盘": "慢慢转就行，别使劲磕，尖和边才留得住。",
                "先包浆，后挂瓷": "先养出一层润光，再往后才亮得像瓷。",
                "先刷沟，再上手": "沟里的灰刷净了，颜色才走得匀。",
                "正转几圈，反转几圈": "换着方向盘，两颗的各处都能摸到。",
            ])
        case .sandalwood:
            material.voice
        case .olivePit:
            PatinaVoice(stages: [
                "素核干净": "没雕花的核，颜色浅，纹路清清楚楚。",
                "沾上手气": "手上的温度和油汗，刚开始往里走。",
                "皮色发黄": "浅皮转成暖黄，从鼓的地方先开始。",
                "黄里透橙": "黄色深了一层，带出点橙来。",
                "核面起润": "摸着不涩了，细纹还看得见。",
                "薄浆成形": "表面结了一层润光，这就是包浆。",
                "橙里透红": "颜色往红里走，鼓的地方比细缝里红得快。",
                "红润匀净": "一串十颗，颜色慢慢靠齐了。",
                "挂上瓷光": "光变硬变亮，像上了一层釉。",
                "深红透亮": "红得深，对着光还透着亮。",
            ], sayings: [
                "橄榄核怕干": "天干、暖风、大太阳都容易让它裂，盘完收进袋子里。",
                "素核看纹": "没有雕花，看的就是核本身的形和细纹。",
                "靠盘不靠晒": "颜色是手慢慢养出来的，晒不出来，还容易裂。",
                "转着圈盘": "每颗都转到，别老摸一面，颜色才匀。",
            ])
        case .bodhi:
            PatinaVoice(stages: [
                "白籽新珠": "刚上手的星月，底子白，黑点和月眼都清楚。",
                "珠面磨滑": "籽面摸着细了，还没有光。",
                "隐隐见光": "侧着看，珠面有一点点亮。",
                "瓷光初挂": "珠子亮得像瓷，星月是先挂瓷的。",
                "瓷面匀亮": "颗颗都亮起来了，亮得匀。",
                "白里泛黄": "手上的油汗吃进去，白底开始暖了。",
                "薄浆上身": "瓷光外头又裹了一层润，这才是包浆。",
                "蜜黄渐浓": "颜色像蜂蜜，一天天厚起来。",
                "细片慢开": "珠面出现细细的裂纹，行里叫开片。",
                "蜜红老浆": "蜜黄里带红，光厚，摸着温。",
            ], sayings: [
                "先挂瓷，后包浆": "先用干净的手盘出亮面，颜色再慢慢养。",
                "干手盘星月": "手汗多的时候先歇歇，白珠子容易花。",
                "有星也有月": "小黑点是星，那个圆窝是月，每颗都有一个月。",
                "开片急不来": "珠面那些细纹，日子长了自己会出来。",
            ])
        case .vajra:
            PatinaVoice(stages: [
                "生籽带涩": "新籽棱尖扎手，真东西这会儿要先刷。",
                "沟底见净": "浮灰下去了，沟沟坎坎都干净。",
                "刺口磨顺": "尖刺磨圆了一点，上手不扎了。",
                "底色匀黄": "盘到这会儿，颜色黄得均匀了。",
                "上手吃汗": "可以多用手盘了，油汗从尖上往里走。",
                "黄里泛红": "颜色往红里走，尖上先红。",
                "沟沿起浆": "沟边上也有润光了，不光是尖上。",
                "红棕匀透": "沟里沟外颜色接近，成了红棕。",
                "尖上挂瓷": "摸得最多的尖上，亮得像瓷。",
                "深红油亮": "通身深红，沟里也透着润。",
            ], sayings: [
                "先刷后盘": "沟深手摸不到，先用刷子刷，再用手盘。",
                "刷子顺着沟走": "顺着纹路刷，沟底的灰才出得来。",
                "五瓣最常见": "从顶上数那几道线，分成几块就是几瓣。",
                "盘一阵，刷一阵": "手汗别留在沟里，常刷刷，颜色才匀。",
            ])
        case .hulu:
            PatinaVoice(stages: [
                "素皮新葫": "没上过手的葫芦，皮色浅，摸着有点干。",
                "皮面擦净": "浮灰擦掉了，干干净净地上手。",
                "皮子发滑": "摸着滑了，颜色还没怎么动。",
                "先见亮光": "葫芦是先亮起来，后头才慢慢变红。",
                "金黄匀净": "整个皮面黄得均匀，没有花。",
                "亮里透黄": "光底下的黄色厚了一层。",
                "黄里泛红": "红色出来了，肚子上摸得多，先红。",
                "红皮渐匀": "上肚、下肚和腰上，颜色慢慢接上了。",
                "红亮如瓷": "又红又亮，像上了一层釉。",
                "枣红老皮": "颜色深得像红枣，皮子又滑又润。",
            ], sayings: [
                "先亮后红": "葫芦先盘出亮光，颜色是后头一点点红起来的。",
                "净手盘葫芦": "手汗重了皮面容易花，擦干再盘。",
                "别忘了盘腰": "腰上手不好进，多转两下，颜色才接得上。",
                "护着龙头": "顶上那截小柄叫龙头，细，别磕着。",
            ])
        case .woodenFish:
            PatinaVoice(stages: [
                "新木新槌": "木头新，槌头也新，还没留下印子。",
                "槌头顺手": "敲过几十下，轻重心里有数了。",
                "落点有痕": "常敲的那一块，有了浅浅的印子。",
                "槌痕发亮": "印子敲得光滑，有一点亮了。",
                "木面发滑": "木头表面不涩了，摸着顺。",
                "边角磨圆": "棱角慢慢磨得圆润了。",
                "木色转深": "颜色比刚来的时候深了一层。",
                "通身见润": "不光是槌点，整个鱼身都有了光。",
                "木色沉红": "深里带红，颜色稳住了。",
                "老木老槌": "敲熟了，木头和槌都有了年头的样子。",
            ], sayings: [
                "轻起轻落": "手腕放松，让槌自己弹回来，声音才脆。",
                "敲在鼓处": "鼓起来的那块最响，别敲开口的边。",
                "肚里是空的": "木鱼掏空了肚子，那道口子就是出声的地方。",
                "木鱼怕干": "放在暖气、空调边上容易裂，挪远一点。",
            ])
        }
    }

    func patinaTint(blend: Double) -> Color {
        let amount = min(1, max(0, blend))
        switch self {
        case .sandalwood:
            return Color(red: 1 - amount * 0.20, green: 0.96 - amount * 0.44, blue: 0.94 - amount * 0.34)
        case .bodhi:
            return Color(red: 1, green: 0.98 - amount * 0.31, blue: 0.95 - amount * 0.45)
        case .hulu:
            return Color(red: 1, green: 0.99 - amount * 0.25, blue: 0.95 - amount * 0.38)
        case .woodenFish:
            return .white
        case .walnut, .olivePit, .vajra:
            return Color(red: 1, green: 0.96 - amount * 0.42, blue: 0.84 - amount * 0.56)
        }
    }
}

extension BeadMaterial {
    var terms: [CollectionTerm] {
        switch self {
        case .sandalwood:
            [.init(word: "牛毛纹", plain: "木头上细细弯弯的短纹，像一根根牛毛。"),
             .init(word: "棕眼", plain: "木头上的小孔，越细，摸着越滑。"),
             .init(word: "金星", plain: "棕眼里一点点发亮的东西，多少都正常。"),
             .init(word: "孔口", plain: "珠子两头穿绳的眼，边上光滑才不磨绳子。")]
        case .amber:
            [.init(word: "鸡油黄", plain: "黄得嫩而匀，像鸡油的颜色。"),
             .init(word: "满蜜", plain: "整颗都不透光，行里叫满蜜。"),
             .init(word: "流纹", plain: "里头像云一样淌开的花纹。")]
        case .agarwood:
            [.init(word: "油线", plain: "木头里深色的细线，是沉香结出来的油。"),
             .init(word: "结油", plain: "颜色深的地方油多，浅的地方木头多。"),
             .init(word: "孔口", plain: "穿绳的眼，凑近闻，这里味道最清楚。")]
        case .turquoise:
            [.init(word: "铁线", plain: "石头上黑褐色的细纹，天生的，颗颗不同。"),
             .init(word: "瓷度", plain: "石头密不密实，越密，摸着越像瓷。"),
             .init(word: "孔口", plain: "穿绳的眼，最容易崩边，摘戴轻一点。")]
        }
    }

    var voice: PatinaVoice {
        switch self {
        case .sandalwood:
            PatinaVoice(stages: [
                "新磨素珠": "刚磨好的珠子，木色浅，还没有光。",
                "木色橙红": "新木头见了空气，先发橙发红。",
                "颜色转沉": "橙红往深里走，行里叫沉色。",
                "牛毛纹清": "木头上细细弯弯的纹路看得清了，像牛毛。",
                "薄浆贴木": "木头表面起了一层贴身的润光。",
                "红里带紫": "红色底下透出紫来，紫檀的本色到了。",
                "木纹见光": "对着光转，木纹会一闪一闪地亮。",
                "沉成深紫": "颜色稳在深紫红，不再一天一个样。",
                "缎光匀润": "亮得柔，像缎子面，不刺眼。",
                "紫黑油亮": "远看近黑，对着光还是紫红的。",
            ], sayings: [
                "紫檀会沉色": "颜色从橙红往紫里走，是木头见了空气和手温。",
                "先布后手": "新紫檀先用棉布盘，手汗重了容易发乌。",
                "木珠少沾水": "木头怕泡，洗手前先摘下来。",
                "盘几天，歇几天": "让木头缓一缓，表面那层光才结得住。",
            ])
        case .amber:
            PatinaVoice(stages: [
                "鸡油嫩黄": "新珠子黄得嫩，像鸡油的颜色。",
                "涩面渐开": "刚磨好的珠子有点发涩，摸顺了才见柔光。",
                "入手就温": "蜜蜡摸着不凉，拿一会儿就暖了。",
                "珠面润滑": "越摸越细，没有涩劲了。",
                "黄色转厚": "颜色深了一点，看着更实。",
                "薄浆上珠": "外头起了一层自己养出来的润光。",
                "蜜色渐浓": "黄往蜜色里走，是见了空气和手温。",
                "橙黄沉稳": "颜色稳在橙黄，不发飘了。",
                "深蜜油润": "像放久了的蜂蜜，厚而润。",
                "老蜜橙红": "黄里透着橙红，要很多年才这样。",
            ], sayings: [
                "蜜蜡怕热": "别放在太阳底下，也别靠近火和热水。",
                "不透的叫蜜蜡": "透亮的叫琥珀，不透光的叫蜜蜡，本是一种东西。",
                "蜜蜡性子软": "跟指甲差不多硬，别和钥匙放在一起。",
                "离香水酒精远点": "这些东西会把珠面弄得发乌。",
            ])
        case .agarwood:
            PatinaVoice(stages: [
                "新珠素木": "木色偏浅，油线一道一道的。",
                "油线清楚": "深色的细线是沉香的油，看得清了。",
                "木面发滑": "木头的毛涩劲儿没了。",
                "油色泛出": "手一温，油色就往外走。",
                "褐色转深": "浅褐变深褐，油线和木头颜色近了。",
                "薄浆贴木": "起了一层薄光，贴着木头，不浮。",
                "油线发亮": "有油的地方，比别处更亮一点。",
                "深褐匀润": "颜色匀了，摸着润。",
                "黑褐沉稳": "颜色稳在黑褐，光是暗暗的。",
                "乌润有光": "近黑，带油光，凑近才看得见纹路。",
            ], sayings: [
                "沉香看油线": "木头里那些深色细线，就是结出来的油。",
                "沉香少沾水": "水会带走油气，洗手前先摘下来。",
                "盘一阵，收一阵": "收进袋子里歇一歇，味道才留得住。",
                "沉香怕串味": "别和香水、樟脑放一起，它会吸味儿。",
            ])
        case .turquoise:
            PatinaVoice(stages: [
                "天青新珠": "天一样的蓝，铁线是黑褐色的细纹。",
                "干涩褪去": "石头刚上手有点干，摸些日子就顺了。",
                "蓝色转正": "颜色比刚来的时候深了一点点。",
                "铁线分明": "黑褐的细线衬着蓝，更清楚了。",
                "珠面起润": "摸着滑，光也柔。",
                "蓝里泛绿": "绿松石吃了手汗会往绿里走，这是常事。",
                "薄浆上珠": "石头表面也能养出一层润光。",
                "青绿渐深": "青色和绿色都厚了。",
                "瓷光匀亮": "亮得像瓷，颗颗都匀。",
                "深青如玉": "颜色深而润，看着像玉。",
            ], sayings: [
                "松石怕汗": "手汗多它容易变绿，擦干手再盘。",
                "铁线是天生的": "石头上黑褐色的细纹叫铁线，颗颗不一样。",
                "松石怕油": "擦了护手霜，等干透了再摸它。",
                "松石怕磕": "它比别的石头脆，摘下来放在软的地方。",
            ])
        }
    }
}
