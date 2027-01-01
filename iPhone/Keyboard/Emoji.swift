/// What people use most, in the order of the keyboard of iOS. All of them would be too much for the memory that iOS gives to a keyboard.
enum Emoji {
    static let all = """
    😀😃😄😁😆😅😂🤣🥲☺️😊😇🙂🙃😉😌😍🥰😘😋😛😜🤪🤨🧐🤓😎🥸🤩🥳😏😒😞😔😟😕🙁😣😖😫😩🥺😢😭😤😠😡🤬🤯😳🥵🥶😱😨😰😥😓🫣🤗🫡🤔🫢🤭🤫😶😐😑😬🫠🙄😯😮😲🥱😴🤤😵🤐🤢🤮🤧😷🤒🤕🤠😈💀👻👽🤖💩
    👋🤚✋👌🤌🤏✌️🤞🫰🤟🤘🤙👈👉👆👇☝️👍👎✊👊🤛🤜👏🙌🫶👐🤲🤝🙏✍️💪👀🧠🫂🙋🙅🙆🤦🤷🏃💃🕺
    🐶🐱🐭🐰🦊🐻🐼🐯🦁🐮🐷🐸🐵🐔🐧🦄🐝🦋🐢🐙🌵🌲🌴🌱🍀🌹🌸🌻🌞🌙⭐️🌟✨⚡️🔥🌈☀️☁️🌧️❄️🌊
    🍎🍌🍉🍓🍑🥭🍍🥑🌶️🍞🧀🥚🍳🥞🍔🍟🍕🌮🌯🥗🍜🍣🍱🍚🍦🍰🎂🍪🍫🍿☕️🍵🧋🍺🍷🥂
    ⚽️🏀🏈⚾️🎾🏐🏆🥇🎮🎲🎯🎸🎧🎤🎬🎨🚗🚕🚌🚓🚲✈️🚀🚉🏠🏫🏥🏖️🌉🗺️
    ⌚️📱💻⌨️📷📺⏰⏳🔋💡💵💰💳🛠️🔑🔒🎁🎈🎉🎊✉️📦📝📚📅📌📎✂️🔍
    ❤️🧡💛💚💙💜🖤🤍💔❤️‍🔥💕💖💯✅☑️❌❓❗️‼️⚠️🚫♻️➡️⬅️🔄🆗🆕🔴🟢🔵
    """.filter { !$0.isWhitespace }.map(String.init)
}
