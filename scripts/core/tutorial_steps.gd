extends RefCounted
## The onboarding tutorial's running order (tutorial.gd): interview scenes and the tasks
## the player does between them, chapter by chapter, as in docs/tutorial_narration_de.md.
##
## A scene: {"scene": id, "who": speaker, "secs": length (of its recorded line, rounded up),
## "mode": FULL or PIP, "take": file id if it plays another scene's video, "live": fires
## and people go on while it plays (else they wait), "setup": what it brings when it starts
## ("house_fire": a house burns out of view, an edge arrow points to it)}. Its video (with the
## voice) is res://assets/tutorial/<take with "_" for ".">.ogv; until that file exists, a
## placeholder card shows the line for `secs` seconds.
## A task: {"task": id} (what it checks and sets up: tutorial.gd), with "scenes" for the
## short scenes it plays on the way (the camera tour's three stops).

const FULL := "full"
const PIP := "pip"

const STEPS := [
	{"scene": "0", "who": "group", "secs": 25, "mode": FULL},
	{"scene": "1.1", "who": "jana", "secs": 16},
	{"task": "camera_tour", "scenes": ["1.1a", "1.1b", "1.1c"]},
	{"scene": "1.2", "who": "jana", "secs": 7},
	{"task": "zoom"},
	{"scene": "1.3", "who": "michael", "secs": 8},
	{"task": "turn"},
	{"scene": "1.4", "who": "jana", "secs": 9},
	{"task": "edge_arrow"},
	{"scene": "1.5", "who": "lukas", "secs": 3},
	{"scene": "2.1", "who": "michael", "secs": 12, "setup": "house_fire"},
	{"task": "select_engine"},
	{"scene": "2.2", "who": "michael", "secs": 6},
	{"task": "send_engine"},
	{"scene": "2.3", "who": "michael", "secs": 15, "live": true},
	{"task": "fire_out"},
	{"scene": "2.4", "who": "jana", "secs": 12},
	{"scene": "3.1", "who": "michael", "secs": 30},
	{"task": "foam"},
	{"scene": "3.2", "who": "michael", "secs": 8},
	{"scene": "4.1", "who": "jana", "secs": 13},
	{"task": "home"},
	{"scene": "4.2", "who": "michael", "secs": 5},
	{"scene": "5.1", "who": "jana", "secs": 8},
	{"task": "pause"},
	{"scene": "5.2", "who": "jana", "secs": 9},
	{"task": "slowmo"},
	{"scene": "5.3", "who": "lukas", "secs": 11},
	{"task": "fast_forward"},
	{"scene": "6.1", "who": "jana", "secs": 13},
	{"task": "mouse_only"},
	{"scene": "6.2", "who": "lukas", "secs": 7},
	{"scene": "7.1", "who": "michael", "secs": 16},
	{"scene": "7.2", "who": "jana", "secs": 18},
	{"task": "rescue"},
	{"scene": "7.3", "who": "jana", "secs": 11},
	{"task": "role"},
	{"scene": "7.4", "who": "michael", "secs": 23},
	{"task": "crash"},
	{"scene": "7.5", "who": "lukas", "secs": 13},
	{"task": "bin"},
	{"scene": "7.6", "who": "lukas", "secs": 5},
	{"scene": "8.1", "who": "jana", "secs": 31},
	{"task": "trees_open"},
	{"scene": "8.2", "who": "lukas", "secs": 21},
	{"task": "tree_node"},
	{"scene": "8.3", "who": "michael", "secs": 6},
	{"scene": "9.1", "who": "jana", "secs": 14, "mode": FULL},
]

## Short scenes played inside a task (camera tour stops).
const SUB_SCENES := {
	"1.1a": {"scene": "1.1a", "who": "jana", "secs": 9},
	"1.1b": {"scene": "1.1b", "who": "jana", "secs": 8},
	"1.1c": {"scene": "1.1c", "who": "michael", "secs": 11},
}

## Placeholder text per scene (German draft of the narration) until the takes are rendered.
## The finished videos carry no subtitles; this text only stands in for them while testing.
const LINES := {
	"0": "Jana: Hey! Schön, dass du da bist. Ich bin die Jana und ich leite hier die Feuerwache. Michael: Ich bin der Michael. Ich fahre die großen Fahrzeuge und schaue, dass die immer laufen. Lukas: Und ich bin der Lukas! Ich bin ganz neu hier. Heute ist mein allererster Tag! Jana: Und deiner auch! Heute gibst du die Befehle. Keine Sorge, wir zeigen dir alles. Schritt für Schritt.",
	"1.1": "Jana: Als Erstes musst du die Stadt gut im Blick haben. Da ist ganz schön was los! Komm, wir schauen uns die Einsätze mal an. Nimm dafür W, A, S, D, oder die Pfeiltasten. Alternativ kannst du auch die rechte Maustaste gedrückt halten und die Maus bewegen.",
	"1.1a": "Jana: Oh, schau mal, da brennt ein Haus! Das passiert bei uns am häufigsten. Da hilft unser Löschfahrzeug, mit ganz viel Wasser.",
	"1.1b": "Jana: Siehst du die gelbe Lichtsäule da? Da wartet jemand am Fenster und braucht Hilfe. Menschen retten ist unsere höchste Priorität.",
	"1.1c": "Michael: Uff, ein Autounfall. Das kaputte Auto versperrt die ganze Straße. Und da drin sind noch Leute eingeklemmt. Keine Sorge, die holen wir später gemeinsam raus.",
	"1.2": "Jana: Gut gemacht! Und jetzt mal näher ran. Drehe einfach am Mausrad. Oder drück Plus und Minus.",
	"1.3": "Michael: Manchmal steht so ein Haus genau im Weg. Kein Problem, dann drehst du die Stadt einfach. Halt das Mausrad gedrückt und zieh zur Seite.",
	"1.4": "Jana: Siehst du die Pfeile am Rand? Die zeigen auf ein Feuer, das du gerade nicht sehen kannst. Klick einfach drauf, und zack, bist du da.",
	"1.5": "Lukas: Okay, cool! Ich seh alles!",
	"2.1": "Michael: Hey, schau mal dort, da brennt ein Gebäude! Jetzt schicken wir ein Fahrzeug los. Erst mal wählst du es aus. Drückt die Zahl von seiner Garage, 1 bis 5. Oder klick unten auf die Garagenkarte.",
	"2.2": "Michael: Und jetzt klick aufs Feuer. Oder auf die Straße direkt daneben. Und los geht's!",
	"2.3": "Michael: Ein bisschen Wasser haben wir im Tank immer dabei. Das reicht aber nur für kurze Zeit. Brauchen wir mehr, schließen wir einen Hydranten an. Dann schnappt sich ein Kamerad einen Schlauch und legt ihn bis zum Auto. Und wenn der Schlauch dran ist, geht uns das Wasser nie aus.",
	"2.4": "Jana: Super, das Feuer ist aus! Und falls du mal das falsche Auto erwischt hast, ist das gar nicht schlimm. Drück einfach Escape. Oder klick nochmal auf das Fahrzeug. Dann ist es nicht mehr ausgewählt.",
	"3.1": "Michael: Pass auf, nicht jedes Feuer ist gleich. Schau immer erst genau hin, bevor du löschst. Ganz normale Flammen? Dann brennt Holz oder Papier. Da hilft Wasser. Dicker schwarzer Rauch? Achtung, das ist Öl oder Fett! Da brauchst du Schaum. Mit Wasser wird's nur schlimmer! Blaue Funken? Da brennt Strom. Da hilft nur CO2. Wasser und Schaum machen's nur schlimmer. Zum Wechseln wählst du das Löschfahrzeug aus und drückst C. Oder du klickst auf das Löschmittel-Symbol.",
	"3.2": "Michael: Genau so! Schaum aufs Fett. Und wenn ein Fahrzeug mal nicht löscht, hat es wahrscheinlich das falsche Löschmittel dabei. Dann wechselst du einfach.",
	"4.1": "Jana: Geschafft, das Feuer ist aus! Jetzt darf das Fahrzeug wieder zurück auf die Wache. In der Garage macht es sich bereit für den nächsten Einsatz. Wähl es aus und drücke R. Oder klick auf seine Garage.",
	"4.2": "Michael: Die Mannschaft packt erst noch alles zusammen. Wir lassen nämlich nie jemanden zurück.",
	"5.1": "Jana: Puh, manchmal passiert ganz viel auf einmal. Dann kannst du einfach die Zeit anhalten. Drück P.",
	"5.2": "Jana: Geht dir alles zu schnell? Dann drückt die Leertaste. Jetzt läuft alles ganz langsam, und du hast Zeit zum Nachdenken.",
	"5.3": "Lukas: Und jetzt mein Lieblingstrick! Wenn gerade nichts los ist, drückt F. Dann rast die Zeit viermal so schnell. Und beim nächsten Alarm wird sie ganz von selbst wieder normal.",
	"6.1": "Jana: So, jetzt bist du ganz allein dran. Und diesmal nur mit der Maus. Keine Tasten! Wähl ein Fahrzeug aus, schick es zum Feuer, lösch es, und dann ab nach Hause damit.",
	"6.2": "Lukas: Wow, wie ein echter Profi! Das war dein erster Einsatz. Und meiner auch!",
	"7.1": "Michael: Wir haben zwei ganz verschiedene Autos. Das große Rote ist unser Löschfahrzeug. Das ist fürs Feuer da. Da sind zwei Trupps drin. Der eine legt den Schlauch zum Hydranten. Der andere löscht mit dem Schlauch in der Hand. Und oben drauf sitzt sogar ein Wasserwerfer.",
	"7.2": "Jana: Und das kleine Auto, das ist der Mannschaftswagen. Der bringt einen Trupp zum Einsatz, und der Trupp rettet Menschen. Steht jemand am Fenster und ruft um Hilfe? Dann wählt den Mannschaftswagen und klickt auf die Person. Der Trupp trägt sie auf der Trage raus. Um den Rest kümmert sich der Rettungswagen.",
	"7.3": "Jana: Übrigens, der Trupp kann auch löschen! Wähl den Mannschaftswagen und drück T. Oder klick auf das Trupp-Symbol. Schon wird aus dem Rettungstrupp ein Löschtrupp.",
	"7.4": "Michael: Oh oh, ein Autounfall! Schick den Mannschaftswagen hin! Der Trupp holt die Leute aus dem Auto und trägt sie raus. Läuft da Benzin aus? Dann muss das Löschfahrzeug Schaum drauf machen. Sonst fängt es nämlich Feuer. Und wenn alles sicher ist, räumt der Abschleppwagen die Straße frei. Überprüfe am besten noch einmal, dass dein Mannschaftswagen auch auf den Rettungstrupp gestellt ist, damit alles reibungslos abläuft.",
	"7.5": "Lukas: Ein paar Einsätze schaffen sogar beide Autos. Zum Beispiel ein brennender Mülleimer. Oder eine brennende Wiese. Schick einfach das Auto, das gerade frei ist. Und wenn das Feuer größer wird, können auch mehrere Fahrzeuge zusammen löschen.",
	"7.6": "Lukas: Großes Auto für Feuer, kleines Auto für Menschen. Alles klar, verstanden!",
	"8.1": "Jana: Nach jeder Schicht gibt's Sterne für dich. Einen, wenn niemand verloren geht. Einen, wenn kein Haus einstürzt. Einen, wenn du schnell warst. Und einen, einfach weil du die Schicht geschafft hast. In der Endlos-Schicht gibt's alle fünf Minuten einen Stern. Und noch einen extra, wenn in den fünf Minuten alles glattgegangen ist. Alle deine Sterne füllen den großen Balken. Ist er voll genug, bekommst du etwas Großes! Eine neue Garage, die Drehleiter, einen neuen Stadtteil oder neue Fahrzeuge.",
	"8.2": "Lukas: Und das Beste: Sterne kannst du auch ausgeben! In drei Bäumen. Bei Einsätze lernst du neue Einsätze kennen, zum Beispiel eine Katze im Baum. Bei Mannschaft wird dein Team besser: schneller fahren, längere Schläuche, mehr Wasser im Tank. Und bei Deko wird die Wache richtig schön: ein Wachenhund, Blumen oder zum Beispiel auch Lichter.",
	"8.3": "Michael: Ach ja, und mit dem Geld aus den Einsätzen kaufst du dir neue Garagen und Fahrzeuge.",
	"9.1": "Jana: Das war's schon! Jetzt weißt du alles, was du brauchst. Und wenn du mal was vergisst: Wir sind immer für dich da. Oh, hörst du das? Da kommt schon der nächste Alarm! Na dann, los. Viel Glück!",
}


## The take (video file id) a scene plays.
static func take_of(step: Dictionary) -> String:
	return str(step.get("take", step.scene))


static func video_path(step: Dictionary) -> String:
	return "res://assets/tutorial/%s.ogv" % take_of(step).replace(".", "_")
