/// Everyday words that are never taken for a misheard name, unless they are written like one.
enum CommonWords {
    /// Before a thing, and never before a name: "a notion", "my clock".
    static let articles: Set = ["a", "an", "the", "this", "that", "each", "every", "one", "another", "no", "my", "your", "our", "his", "her", "their",
                                "its", "some", "any", "first", "last", "whole", "next", "more"]

    /// Words that say nothing about what a sentence is about.
    static let small = articles.union(words("""
        about after again all also am and are as at be because been before being but by can could did do does doing done down even few find \
        for from get give go going got had has have having he here hers him how if in into is it just know let like look made make many may \
        maybe me mine most much must need new nor not now of off on once only open or other out over own please project projects put said \
        same say see she should show so something still such take tell than them then there these they thing things think those through time \
        to today together too two under until up us use used very want was we were what when where which while who whom whose why will with \
        work would write yes yesterday yet you
        """))

    static func contains(_ word: String) -> Bool { small.contains(word.lowercased()) || bare.contains(word.lowercased()) }

    /// Words that often stand without an article, as a name does: "of course", "at home", "by hand", "for free", "we need money".
    private static let bare = words("""
        above accident account action advance advice afternoon air anger art attention average bad balance beauty bed beer behalf below black \
        blood blue board body bottom bread breakfast brief brown business bus cancer car care case cash certain chance change charge church \
        class code coffee cold color colour common company concern content contrast control cost course court credit crime danger dark data \
        date day death debt default degree demand depth design detail details dinner distance doubt duty earth east education effect effort \
        email end energy english evening everybody everyone evidence example exercise existence experience fact failure faith fall family far \
        fashion fear fire fish focus food foot force form freedom free friends front fruit full fun future gas general glass gold good \
        government grass gray green growth hair half hand hands harm health heart heat height help high history hold holiday home hope hospital hour \
        house ice impact income industry information inside instance insurance interest internet iron issue joy justice kids kind knowledge \
        labor land language large law least left length less life light line literature little long loss love low luck lunch mail mankind \
        math matter means meat medicine memory metal midnight milk mind minute mistake moment money month morning music nature need news night noise \
        noon north nothing nobody oil order outside page pain paper parallel part particular parts peace people person place plane pleasure \
        plenty police policy politics power practice pressure prison private production progress proof property public purpose quality rain \
        reach real reality reason recently red relief research respect response rest return rice right risk room safety salt sale sales school \
        science sea search second sense service shape short side sight silence size skin sleep snow society soil someone somebody sound south \
        space speech speed spirit spite sport sports spring stock stone strength stress study stuff style success sugar summer sun support \
        sure sync talk tax tea teaching technology terms text theory thought title top touch town trade traffic training transport trouble \
        trust truth turn type understanding usual vacation vain value view violence walk war waste water way wealth weather web week weekend \
        weight west white wind wine winter wood writing year yellow
        """)

    private static func words(_ text: String) -> Set<String> { Set(text.split(separator: " ").map(String.init)) }
}
