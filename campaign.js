/* M41: Ascension campaign engine and original chapter content. Local narrative rewards only. */
const M41Campaign = (function create(data){
  function fresh(){return {events:[],chapterIndex:0,sceneIndex:0,reputation:Object.fromEntries(data.factions.map(f=>[f.id,0])),discoveries:[],choices:[],victories:[],completed:[]}}
  function current(state){const chapter=data.chapters[state.chapterIndex];return {chapter,scene:chapter?.scenes[state.sceneIndex]}}
  function addDiscovery(state,item){if(item&&!state.discoveries.some(x=>x.id===item.id))state.discoveries.push({...item})}
  function apply(state,event){
    const {chapter,scene}=current(state);if(!scene||event.scene!==scene.id)return false;
    if(scene.type==="choice"){
      if(event.type!=="choice")return false;const option=scene.options.find(o=>o.id===event.choice);if(!option)return false;
      for(const [f,n] of Object.entries(option.rep)){if(Object.hasOwn(state.reputation,f))state.reputation[f]+=n}
      addDiscovery(state,option.intel);state.choices.push({scene:scene.id,title:scene.title,choice:option.label,outcome:option.outcome});
    }else if(scene.type==="battle"){
      if(event.type!=="win")return false;state.victories.push({id:scene.id,name:scene.foe.name});
    }else if(event.type!=="continue")return false;
    state.events.push({scene:event.scene,type:event.type,...(event.type==="choice"?{choice:event.choice}:{})});
    state.sceneIndex++;
    if(state.sceneIndex===chapter.scenes.length){addDiscovery(state,chapter.reward);state.completed.push(chapter.id);state.chapterIndex++;state.sceneIndex=0}
    return true;
  }
  function restore(events){const state=fresh();if(Array.isArray(events))for(const event of events.slice(0,100)){if(!event||typeof event!=="object"||!apply(state,event))break}return state}
  function available(state){return data.chapters.map((chapter,index)=>({...chapter,status:state.completed.includes(chapter.id)?"complete":state.chapterIndex===index?"active":"locked"}))}
  function eventFor(state,type,choice){const {scene}=current(state);return scene?{scene:scene.id,type,...(type==="choice"?{choice}:{})}:null}
  function totalScenes(){return data.chapters.reduce((n,c)=>n+c.scenes.length,0)}
  return {data,fresh,restore,current,apply,available,eventFor,totalScenes};
})({
  "version": 1,
  "chapters": [
    {
      "id": "disturbance",
      "title": "The Disturbance",
      "location": "Urmston Station",
      "subtitle": "A signal between two worlds",
      "theme": "station",
      "reward": {
        "id": "timepiece",
        "name": "Fractured Timepiece",
        "kind": "Relic record",
        "desc": "A stopped clock whose hands move only when Aether is near."
      },
      "scenes": [
        {
          "id": "d1",
          "type": "dialogue",
          "speaker": "Aether transmission",
          "title": "The clock that stopped",
          "text": "Rain falls over Urmston. As the last train pulls away, every clock on the platform stops at the same instant. A violet pulse runs through the rails. Nobody else seems to notice. A stationkeeper looks straight at you. “You saw that, didn't you?”"
        },
        {
          "id": "d2",
          "type": "choice",
          "speaker": "Stationkeeper Ellis",
          "title": "The missing passenger",
          "text": "Ellis holds a cracked pocket watch. A silhouette has been trapped in the signal. He asks you to help before it fades, but the watch may reveal why the disturbance began.",
          "options": [
            {
              "id": "help",
              "label": "Help the passenger",
              "detail": "Follow Ellis and protect whoever is trapped.",
              "rep": {
                "gold": 2
              },
              "intel": {
                "id": "witness",
                "name": "Ellis's Testimony",
                "kind": "Intel",
                "desc": "The stationkeeper confirms the pulses are getting stronger."
              },
              "outcome": "Ellis trusts you with the station's secret. The Golden Order takes notice."
            },
            {
              "id": "investigate",
              "label": "Investigate the watch",
              "detail": "Read the signal before intervening.",
              "rep": {
                "phantom": 2
              },
              "intel": {
                "id": "frequency",
                "name": "Signal Frequency",
                "kind": "Intel",
                "desc": "The pulse repeats in a pattern leading toward Golden Hill."
              },
              "outcome": "You trace a frequency beneath the clock. The Phantom Syndicate takes notice."
            }
          ]
        },
        {
          "id": "d3",
          "type": "battle",
          "speaker": "Aether anomaly",
          "title": "Signal Wraith",
          "text": "The cracked watch releases a figure made of static and rain. It blocks the platform in the Aether realm. Dispel it before the signal collapses.",
          "foe": {
            "name": "Signal Wraith",
            "stats": {
              "Strength": 6,
              "Speed": 7,
              "Endurance": 7,
              "Defence": 6,
              "Agility": 8,
              "Vitality": 4,
              "Focus": 6,
              "Aether": 7
            },
            "hp": 65,
            "pattern": [
              "strike",
              "bolt",
              "guard",
              "heavy"
            ],
            "hint": "It alternates between physical strikes and Aether bolts."
          }
        },
        {
          "id": "d4",
          "type": "dialogue",
          "speaker": "Stationkeeper Ellis",
          "title": "A world beneath our own",
          "text": "The wraith dissolves. Ellis picks up the watch, but its hands now turn backwards. “This isn't the only breach,” he says. “Go to Golden Hill. Find Mara Vale before the next signal.” The streets return to normal, but you know the world will never look the same."
        }
      ]
    },
    {
      "id": "awakening",
      "title": "The Awakening",
      "location": "Golden Hill",
      "subtitle": "The first test of resolve",
      "theme": "hill",
      "reward": {
        "id": "aether-sign",
        "name": "Aether Insignia",
        "kind": "Relic record",
        "desc": "A mark of recognition from the Golden Hill Sentinel. It is not an online rank or stat boost."
      },
      "scenes": [
        {
          "id": "a1",
          "type": "dialogue",
          "speaker": "Mara Vale · Golden Order",
          "title": "An invitation",
          "text": "At Golden Hill in the Aether realm, a ring of lanterns rises from the mist. Mara Vale guards the breach. “The signal chooses nobody. What matters is what you do with what you've found.” Across the ring, an Iron Collective fighter offers a different path."
        },
        {
          "id": "a2",
          "type": "choice",
          "speaker": "Mara Vale",
          "title": "What is power for?",
          "text": "Mara offers to teach you to control Aether without harming the streets above. The Iron Collective argues that the only reliable defence is overwhelming strength. You can listen to either, or follow your own judgment.",
          "options": [
            {
              "id": "protect",
              "label": "Learn the Golden Order's discipline",
              "detail": "Protection before prestige.",
              "rep": {
                "gold": 3
              },
              "intel": {
                "id": "order-code",
                "name": "Golden Order Oath",
                "kind": "Faction record",
                "desc": "Power is held in trust for those who cannot see the Aether."
              },
              "outcome": "Mara shares the Order's oath. You earn her confidence."
            },
            {
              "id": "strength",
              "label": "Train with the Iron Collective",
              "detail": "Master the trial through strength.",
              "rep": {
                "iron": 3
              },
              "intel": {
                "id": "iron-code",
                "name": "Iron Collective Creed",
                "kind": "Faction record",
                "desc": "Strength is a responsibility that must be earned."
              },
              "outcome": "The Collective recognises your resolve."
            },
            {
              "id": "independent",
              "label": "Remain independent",
              "detail": "Hear both sides without swearing allegiance.",
              "rep": {
                "gold": 1,
                "iron": 1,
                "phantom": 1
              },
              "intel": {
                "id": "independent",
                "name": "Independent Path",
                "kind": "Faction record",
                "desc": "No faction owns your allegiance."
              },
              "outcome": "Both factions agree to respect your independence — for now."
            }
          ]
        },
        {
          "id": "a3",
          "type": "battle",
          "speaker": "Golden Hill trial",
          "title": "Hollow Sentinel",
          "text": "A stone guardian steps into the lantern circle. Its armour is heavy; its rhythm is slow. Learn to conserve resources and choose the right opening.",
          "foe": {
            "name": "Hollow Sentinel",
            "stats": {
              "Strength": 9,
              "Speed": 6,
              "Endurance": 9,
              "Defence": 12,
              "Agility": 5,
              "Vitality": 8,
              "Focus": 7,
              "Aether": 6
            },
            "hp": 82,
            "pattern": [
              "guard",
              "heavy",
              "strike",
              "recover",
              "heavy"
            ],
            "hint": "It guards before heavy attacks. Use recovery and Aether attacks to break its rhythm."
          }
        },
        {
          "id": "a4",
          "type": "dialogue",
          "speaker": "Mara Vale",
          "title": "The first fracture",
          "text": "The sentinel kneels. The lanterns form an emblem in the air — not a rank, but recognition of your judgment. Mara warns that a second signal has appeared between Flixton and Davyhulme. Two factions are already moving toward it."
        }
      ]
    },
    {
      "id": "divided",
      "title": "The Divided District",
      "location": "Flixton / Davyhulme",
      "subtitle": "An uneasy alliance",
      "theme": "district",
      "reward": {
        "id": "district-map",
        "name": "District Cipher",
        "kind": "Intel",
        "desc": "A map fragment revealing the direction of a buried Aether source."
      },
      "scenes": [
        {
          "id": "v1",
          "type": "dialogue",
          "speaker": "Flixton Phantom",
          "title": "Two rival claims",
          "text": "An encrypted message leads you between Flixton and Davyhulme. The Phantom Syndicate and Iron Collective have intercepted the same cipher. Each claims the other intends to open a dangerous breach. An Aether distortion grows between them."
        },
        {
          "id": "v2",
          "type": "choice",
          "speaker": "Rival envoys",
          "title": "Choose your approach",
          "text": "Both groups demand the cipher. You can mediate, investigate the cipher in secret, or insist that the breach must be dealt with before either side lays claim to it.",
          "options": [
            {
              "id": "mediate",
              "label": "Broker a truce",
              "detail": "Keep the factions talking.",
              "rep": {
                "gold": 2,
                "iron": 1,
                "phantom": 1
              },
              "intel": {
                "id": "truce",
                "name": "District Accord",
                "kind": "Faction record",
                "desc": "A fragile alliance against the growing breach."
              },
              "outcome": "Both envoys agree to stand down."
            },
            {
              "id": "cipher",
              "label": "Decode the cipher",
              "detail": "Uncover the truth rather than choose sides.",
              "rep": {
                "phantom": 3,
                "forgotten": 1
              },
              "intel": {
                "id": "shadow-code",
                "name": "Shadow Cipher",
                "kind": "Intel",
                "desc": "The cipher predates the factions. Someone altered its meaning."
              },
              "outcome": "The Phantom Syndicate shares a hidden fragment of the code."
            },
            {
              "id": "defend",
              "label": "Defend the district",
              "detail": "Put the residents above faction rivalries.",
              "rep": {
                "gold": 2,
                "iron": 2
              },
              "intel": {
                "id": "defender",
                "name": "Defender's Pledge",
                "kind": "Faction record",
                "desc": "A promise to contain the distortion before settling old disputes."
              },
              "outcome": "The rivals agree that the breach is the immediate threat."
            }
          ]
        },
        {
          "id": "v3",
          "type": "battle",
          "speaker": "The fracture",
          "title": "Rift Echo",
          "text": "The distortion becomes a swift double of a fighter. It darts between the envoys, feeding on their conflict. You step into the circle and challenge it.",
          "foe": {
            "name": "Rift Echo",
            "stats": {
              "Strength": 8,
              "Speed": 10,
              "Endurance": 8,
              "Defence": 7,
              "Agility": 12,
              "Vitality": 7,
              "Focus": 11,
              "Aether": 9
            },
            "hp": 85,
            "pattern": [
              "strike",
              "bolt",
              "strike",
              "heavy",
              "recover"
            ],
            "hint": "The Echo is evasive. A heavy blow can punish it when it recovers."
          }
        },
        {
          "id": "v4",
          "type": "dialogue",
          "speaker": "The rival envoys",
          "title": "A clue under the Meadows",
          "text": "The Echo dissolves into a pattern of lights. The cipher finally opens: its lines mark the Meadows, where an older source of Aether has begun to stir. Neither faction can deny what you uncovered. A new voice answers the signal."
        }
      ]
    },
    {
      "id": "meadows",
      "title": "Beneath the Meadows",
      "location": "The Meadows",
      "subtitle": "The source remembers",
      "theme": "meadows",
      "reward": {
        "id": "meadows-crystal",
        "name": "Meadows Crystal",
        "kind": "Relic record",
        "desc": "A crystal holding the memory of the ancient Aether source, recorded in your campaign Codex."
      },
      "scenes": [
        {
          "id": "m1",
          "type": "dialogue",
          "speaker": "Meadows Covenant",
          "title": "The ancient current",
          "text": "In the hidden version of the Meadows, pale lights drift over the dark water. A keeper of the Covenant meets you at the edge of the vision. “The Aether was here long before the factions. Something has been listening to its echoes.”"
        },
        {
          "id": "m2",
          "type": "choice",
          "speaker": "Covenant keeper",
          "title": "Preserve or uncover",
          "text": "Beneath the vision lies an ancient seal. The Covenant asks you to restore it. A whisper from the Forgotten offers a glimpse of the history erased from it. Either choice can expose the truth, but not without consequences.",
          "options": [
            {
              "id": "restore",
              "label": "Preserve the seal",
              "detail": "Protect the source first.",
              "rep": {
                "meadows": 4,
                "gold": 1
              },
              "intel": {
                "id": "seal",
                "name": "Covenant Seal",
                "kind": "Faction record",
                "desc": "A symbol used to preserve rather than command the source."
              },
              "outcome": "The Covenant accepts your pledge to safeguard the Meadows."
            },
            {
              "id": "uncover",
              "label": "Study the forgotten inscription",
              "detail": "Learn why the seal was made.",
              "rep": {
                "forgotten": 3,
                "phantom": 1
              },
              "intel": {
                "id": "inscription",
                "name": "Forgotten Inscription",
                "kind": "Intel",
                "desc": "One faction was erased from the record, not defeated."
              },
              "outcome": "The whisper reveals a name the factions have tried to forget."
            },
            {
              "id": "balance",
              "label": "Share the discovery",
              "detail": "Learn from the seal without breaking it.",
              "rep": {
                "meadows": 2,
                "forgotten": 1,
                "gold": 1
              },
              "intel": {
                "id": "balance",
                "name": "Keeper's Agreement",
                "kind": "Faction record",
                "desc": "A plan to study the old record without disturbing the source."
              },
              "outcome": "The keeper allows you to record the inscription while restoring the seal."
            }
          ]
        },
        {
          "id": "m3",
          "type": "battle",
          "speaker": "Ancient guardian",
          "title": "Meadows Guardian",
          "text": "The seal summons a figure of roots, light and old stone. This is a test rather than an invasion. The guardian changes from defence to a sudden Aether surge. Face it with patience.",
          "foe": {
            "name": "Meadows Guardian",
            "stats": {
              "Strength": 10,
              "Speed": 8,
              "Endurance": 11,
              "Defence": 10,
              "Agility": 8,
              "Vitality": 10,
              "Focus": 9,
              "Aether": 12
            },
            "hp": 100,
            "pattern": [
              "guard",
              "bolt",
              "heavy",
              "recover",
              "strike"
            ],
            "hint": "Its guard absorbs a direct blow. Watch the next Aether attack and pace your energy."
          }
        },
        {
          "id": "m4",
          "type": "dialogue",
          "speaker": "Covenant keeper",
          "title": "The Forgotten Ones",
          "text": "The guardian recedes, leaving a luminous crystal. Inside you see the silhouettes of a fifth faction: the Forgotten. The station signal was not a random event. It was a summons. Your next journey will take you deeper into M41's forgotten history."
        }
      ]
    }
  ],
  "factions": [
    {
      "id": "gold",
      "name": "Golden Order",
      "description": "Protect the people of M41.",
      "color": "#efcc89"
    },
    {
      "id": "iron",
      "name": "Iron Collective",
      "description": "Strength earns responsibility.",
      "color": "#e8a48a"
    },
    {
      "id": "phantom",
      "name": "Phantom Syndicate",
      "description": "Knowledge is power in the shadows.",
      "color": "#bba0ff"
    },
    {
      "id": "meadows",
      "name": "Meadows Covenant",
      "description": "Preserve the hidden Aether.",
      "color": "#8fdaa9"
    },
    {
      "id": "forgotten",
      "name": "The Forgotten",
      "description": "Seek the truths others conceal.",
      "color": "#8ac8f4"
    }
  ],
  "future": [
    {
      "title": "The Forgotten Ones",
      "location": "Undiscovered"
    },
    {
      "title": "The Fracture",
      "location": "Undiscovered"
    },
    {
      "title": "The Ascension War",
      "location": "Undiscovered"
    },
    {
      "title": "Beyond M41",
      "location": "Undiscovered"
    }
  ],
  "rivals": [
    {
      "id": "cpu_01",
      "name": "Flixton Phantom",
      "style": "Agility and evasion",
      "desc": "A mysterious fighter associated with Flixton.",
      "color": "#bba0ff"
    },
    {
      "id": "cpu_02",
      "name": "Davyhulme Titan",
      "style": "Strength and pressure",
      "desc": "A relentless rival who favours direct confrontation.",
      "color": "#efcc89"
    }
  ]
});
