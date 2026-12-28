import Foundation

extension GuideLibrary {
    static let radarrGuide = Guide(
        topic: .service(.radarr),
        title: t("Radarr", "Radarr"),
        summary: t("Films: downloads, blocked imports and coming releases.", "Films : téléchargements, imports bloqués et sorties à venir."),
        sections: [
            GuideSection(.purpose, [
                .paragraph(t("PatchNode shows the films being downloaded, the imports that need you, the disks almost full and the releases of the next 30 days. A download can be removed, or blocklisted so that Radarr looks for another release.", "PatchNode affiche les films en cours de téléchargement, les imports qui ont besoin de vous, les disques presque pleins et les sorties des 30 prochains jours. Un téléchargement peut être supprimé, ou mis en liste de blocage pour que Radarr cherche une autre version.")),
                .paragraph(t("Pause and resume need qBittorrent: add it to PatchNode too, and each download is shown once.", "La pause et la reprise passent par qBittorrent : ajoutez-le aussi à PatchNode, et chaque téléchargement n’apparaît qu’une fois.")),
            ]),
            GuideSection(.setup, [
                .steps([
                    t("Open Settings › General › Security and copy the API key.", "Ouvrez Settings › General › Security et copiez la clé API (API Key)."),
                    t("Paste it in PatchNode, with the HTTPS address of the service.", "Collez-la dans PatchNode, avec l’adresse HTTPS du service."),
                ]),
                .paragraph(t("If the service has a URL Base (Settings › General), add it at the end of the address, for example https://media.example.com/radarr.", "Si le service a une URL Base (Settings › General), ajoutez-la à la fin de l’adresse, par exemple https://media.example.com/radarr.")),
            ]),
            GuideSection(.rights, [
                .warning(t("Their API has no read-only key: this one can change everything in the service. PatchNode only removes downloads from the queue, after a confirmation naming them. Keep the service reachable only through your private network.", "Leur API n’a pas de clé en lecture seule : celle-ci peut tout modifier dans le service. PatchNode ne fait que retirer des téléchargements de la file, après une confirmation qui les nomme. Gardez le service accessible uniquement par votre réseau privé.")),
            ]),
            GuideSection(.reverseProxy, [
                .code("Domain Names:  radarr.example.com\nScheme:        http\nForward Host:  192.0.2.60\nForward Port:  7878"),
            ]),
            GuideSection(.verify, [
                .code("read -rs KEY\ncurl -sS -H \"X-Api-Key: $KEY\" https://radarr.example.com/api/v3/system/status"),
                .paragraph(t("The answer is a JSON text with the version of the service.", "La réponse est un texte JSON avec la version du service.")),
            ]),
        ],
        troubleshooting: []
    )

    static let sonarrGuide = Guide(
        topic: .service(.sonarr),
        title: t("Sonarr", "Sonarr"),
        summary: t("Series: downloads, blocked imports and coming episodes.", "Séries : téléchargements, imports bloqués et épisodes à venir."),
        sections: [
            GuideSection(.purpose, [
                .paragraph(t("PatchNode shows the episodes being downloaded (a season pack counts once), the imports that need you, the disks almost full and the episodes of the next 30 days. A download can be removed, or blocklisted so that Sonarr looks for another release.", "PatchNode affiche les épisodes en cours de téléchargement (une saison complète compte une fois), les imports qui ont besoin de vous, les disques presque pleins et les épisodes des 30 prochains jours. Un téléchargement peut être supprimé, ou mis en liste de blocage pour que Sonarr cherche une autre version.")),
                .paragraph(t("Pause and resume need qBittorrent: add it to PatchNode too, and each download is shown once.", "La pause et la reprise passent par qBittorrent : ajoutez-le aussi à PatchNode, et chaque téléchargement n’apparaît qu’une fois.")),
            ]),
            GuideSection(.setup, [
                .steps([
                    t("Open Settings › General › Security and copy the API key.", "Ouvrez Settings › General › Security et copiez la clé API (API Key)."),
                    t("Paste it in PatchNode, with the HTTPS address of the service.", "Collez-la dans PatchNode, avec l’adresse HTTPS du service."),
                ]),
                .paragraph(t("If the service has a URL Base (Settings › General), add it at the end of the address, for example https://media.example.com/radarr.", "Si le service a une URL Base (Settings › General), ajoutez-la à la fin de l’adresse, par exemple https://media.example.com/radarr.")),
            ]),
            GuideSection(.rights, [
                .warning(t("Their API has no read-only key: this one can change everything in the service. PatchNode only removes downloads from the queue, after a confirmation naming them. Keep the service reachable only through your private network.", "Leur API n’a pas de clé en lecture seule : celle-ci peut tout modifier dans le service. PatchNode ne fait que retirer des téléchargements de la file, après une confirmation qui les nomme. Gardez le service accessible uniquement par votre réseau privé.")),
            ]),
            GuideSection(.reverseProxy, [
                .code("Domain Names:  sonarr.example.com\nScheme:        http\nForward Host:  192.0.2.61\nForward Port:  8989"),
            ]),
            GuideSection(.verify, [
                .code("read -rs KEY\ncurl -sS -H \"X-Api-Key: $KEY\" https://sonarr.example.com/api/v3/system/status"),
                .paragraph(t("The answer is a JSON text with the version of the service.", "La réponse est un texte JSON avec la version du service.")),
            ]),
        ],
        troubleshooting: []
    )

    static let lidarrGuide = Guide(
        topic: .service(.lidarr),
        title: t("Lidarr", "Lidarr"),
        summary: t("Music: downloads, blocked imports and coming albums.", "Musique : téléchargements, imports bloqués et albums à venir."),
        sections: [
            GuideSection(.purpose, [
                .paragraph(t("PatchNode shows the albums being downloaded, the imports that need you, the disks almost full and the albums of the next 30 days.", "PatchNode affiche les albums en cours de téléchargement, les imports qui ont besoin de vous, les disques presque pleins et les albums des 30 prochains jours.")),
                .paragraph(t("Pause and resume need qBittorrent: add it to PatchNode too, and each download is shown once.", "La pause et la reprise passent par qBittorrent : ajoutez-le aussi à PatchNode, et chaque téléchargement n’apparaît qu’une fois.")),
            ]),
            GuideSection(.setup, [
                .steps([
                    t("Open Settings › General › Security and copy the API key.", "Ouvrez Settings › General › Security et copiez la clé API (API Key)."),
                    t("Paste it in PatchNode, with the HTTPS address of the service.", "Collez-la dans PatchNode, avec l’adresse HTTPS du service."),
                ]),
                .paragraph(t("If the service has a URL Base (Settings › General), add it at the end of the address, for example https://media.example.com/radarr.", "Si le service a une URL Base (Settings › General), ajoutez-la à la fin de l’adresse, par exemple https://media.example.com/radarr.")),
            ]),
            GuideSection(.rights, [
                .warning(t("Their API has no read-only key: this one can change everything in the service. PatchNode only removes downloads from the queue, after a confirmation naming them. Keep the service reachable only through your private network.", "Leur API n’a pas de clé en lecture seule : celle-ci peut tout modifier dans le service. PatchNode ne fait que retirer des téléchargements de la file, après une confirmation qui les nomme. Gardez le service accessible uniquement par votre réseau privé.")),
            ]),
            GuideSection(.reverseProxy, [
                .code("Domain Names:  lidarr.example.com\nScheme:        http\nForward Host:  192.0.2.62\nForward Port:  8686"),
            ]),
            GuideSection(.verify, [
                .code("read -rs KEY\ncurl -sS -H \"X-Api-Key: $KEY\" https://lidarr.example.com/api/v1/system/status"),
                .paragraph(t("The answer is a JSON text with the version of the service.", "La réponse est un texte JSON avec la version du service.")),
            ]),
        ],
        troubleshooting: []
    )

    static let prowlarrGuide = Guide(
        topic: .service(.prowlarr),
        title: t("Prowlarr", "Prowlarr"),
        summary: t("Indexers that fail or stay silent.", "Les indexeurs en panne ou muets."),
        sections: [
            GuideSection(.purpose, [
                .paragraph(t("A single silent indexer can hold up or empty every search. PatchNode reads the last searches and points at the indexers Prowlarr put aside, those that never find anything while others do, and those that leave no trace at all.", "Un seul indexeur muet peut retarder ou vider toutes les recherches. PatchNode lit les dernières recherches et signale les indexeurs mis de côté par Prowlarr, ceux qui ne trouvent jamais rien alors que d’autres trouvent, et ceux qui ne laissent aucune trace.")),
            ]),
            GuideSection(.setup, [
                .steps([
                    t("Open Settings › General › Security and copy the API key.", "Ouvrez Settings › General › Security et copiez la clé API (API Key)."),
                    t("Paste it in PatchNode, with the HTTPS address of the service.", "Collez-la dans PatchNode, avec l’adresse HTTPS du service."),
                ]),
            ]),
            GuideSection(.rights, [
                .paragraph(t("PatchNode only reads Prowlarr. Its API key could change everything though: keep the service reachable only through your private network.", "PatchNode ne fait que lire Prowlarr. Sa clé API pourrait pourtant tout modifier : gardez le service accessible uniquement par votre réseau privé.")),
            ]),
            GuideSection(.reverseProxy, [
                .code("Domain Names:  prowlarr.example.com\nScheme:        http\nForward Host:  192.0.2.63\nForward Port:  9696"),
            ]),
            GuideSection(.verify, [
                .code("read -rs KEY\ncurl -sS -H \"X-Api-Key: $KEY\" https://prowlarr.example.com/api/v1/system/status"),
                .paragraph(t("The answer is a JSON text with the version of the service.", "La réponse est un texte JSON avec la version du service.")),
            ]),
        ],
        troubleshooting: [
            GuideTroubleshooting(nil, t("An indexer is reported although you left it out on purpose", "Un indexeur est signalé alors que vous l’avez écarté exprès"), [
                .paragraph(t("PatchNode only looks at the indexers enabled in Prowlarr. If your applications don't use this one, disable it there.", "PatchNode ne regarde que les indexeurs activés dans Prowlarr. Si vos applications n’utilisent pas celui-ci, désactivez-le dans Prowlarr.")),
            ]),
        ]
    )

    static let qBittorrentGuide = Guide(
        topic: .service(.qBittorrent),
        title: t("qBittorrent", "qBittorrent"),
        summary: t("Torrents: progress, pause, resume and delete.", "Torrents : avancement, pause, reprise et suppression."),
        sections: [
            GuideSection(.purpose, [
                .paragraph(t("PatchNode shows the unfinished torrents with their speed and time left. Each can be paused, resumed or deleted, with or without its files, after a confirmation. Finished torrents that only seed are not listed.", "PatchNode affiche les torrents non terminés avec leur vitesse et le temps restant. Chacun peut être mis en pause, repris ou supprimé, avec ou sans ses fichiers, après confirmation. Les torrents terminés qui ne font que partager ne sont pas listés.")),
            ]),
            GuideSection(.setup, [
                .steps([
                    t("In qBittorrent, open Tools › Options › Web UI and turn on the web interface.", "Dans qBittorrent, ouvrez Outils › Options › Interface Web et activez l’interface web."),
                    t("Set a user name and a long password there.", "Définissez-y un nom d’utilisateur et un long mot de passe."),
                    t("Enter the same user name and password in PatchNode.", "Saisissez le même nom d’utilisateur et le même mot de passe dans PatchNode."),
                ]),
            ]),
            GuideSection(.rights, [
                .warning(t("qBittorrent has a single account with every right, and bans an address after a few wrong passwords (5 by default, for an hour). PatchNode sends a refused password only once, then waits for you. Keep the interface reachable only through your private network.", "qBittorrent n’a qu’un compte, avec tous les droits, et bannit une adresse après quelques mots de passe erronés (5 par défaut, pendant une heure). PatchNode n’envoie qu’une fois un mot de passe refusé, puis vous attend. Gardez l’interface accessible uniquement par votre réseau privé.")),
            ]),
            GuideSection(.reverseProxy, [
                .code("Domain Names:  torrent.example.com\nScheme:        http\nForward Host:  192.0.2.64\nForward Port:  8080"),
                .paragraph(t("If qBittorrent answers 401 or shows a blank page behind the proxy, add the domain name in Server domains, in the Web UI options.", "Si qBittorrent répond 401 ou affiche une page vide derrière le proxy, ajoutez le nom de domaine dans Domaines de serveur, dans les options de l’interface web.")),
            ]),
            GuideSection(.verify, [
                .code("read -rs PASS\ncurl -sS -i --data-urlencode \"username=admin\" \\\n  --data-urlencode \"password=$PASS\" \\\n  https://torrent.example.com/api/v2/auth/login"),
                .paragraph(t("The answer is Ok. (or 204 with recent versions), with a session cookie.", "La réponse est Ok. (ou 204 avec les versions récentes), avec un cookie de session.")),
            ]),
        ],
        troubleshooting: []
    )

    static let seerrGuide = Guide(
        topic: .service(.seerr),
        title: t("Seerr", "Seerr"),
        summary: t("Search films and series, and request them.", "Chercher des films et des séries, et les demander."),
        sections: [
            GuideSection(.purpose, [
                .paragraph(t("PatchNode's search finds films and series through Seerr and says whether they are already there or requested. A request is sent after a confirmation. Overseerr and Jellyseerr work the same way.", "La recherche de PatchNode trouve les films et séries grâce à Seerr et indique s’ils sont déjà là ou demandés. Une demande part après confirmation. Overseerr et Jellyseerr fonctionnent de la même façon.")),
            ]),
            GuideSection(.setup, [
                .steps([
                    t("In Seerr, open Settings › General and copy the API key.", "Dans Seerr, ouvrez Paramètres › Général et copiez la clé API."),
                    t("Paste it in PatchNode, with the HTTPS address of the service.", "Collez-la dans PatchNode, avec l’adresse HTTPS du service."),
                ]),
            ]),
            GuideSection(.rights, [
                .paragraph(t("This key acts as the administrator: requests are approved at once. PatchNode only searches, counts the pending requests and sends the ones you confirm.", "Cette clé agit comme l’administrateur : les demandes sont approuvées aussitôt. PatchNode ne fait que chercher, compter les demandes en attente et envoyer celles que vous confirmez.")),
            ]),
            GuideSection(.reverseProxy, [
                .code("Domain Names:  requests.example.com\nScheme:        http\nForward Host:  192.0.2.65\nForward Port:  5055"),
            ]),
            GuideSection(.verify, [
                .code("read -rs KEY\ncurl -sS -H \"X-Api-Key: $KEY\" https://requests.example.com/api/v1/request/count"),
                .paragraph(t("The answer counts the requests by state.", "La réponse compte les demandes par état.")),
            ]),
        ],
        troubleshooting: []
    )

    static let aurralGuide = Guide(
        topic: .service(.aurral),
        title: t("Aurral", "Aurral"),
        summary: t("Search music, and request an album or a track.", "Chercher de la musique, et demander un album ou un titre."),
        sections: [
            GuideSection(.purpose, [
                .paragraph(t("PatchNode's search finds albums and tracks through Aurral and requests them after a confirmation. The Media screen shows what Aurral is looking for, and the tracks waiting for your choice.", "La recherche de PatchNode trouve les albums et titres grâce à Aurral et les demande après confirmation. L’écran Médias montre ce qu’Aurral cherche, et les titres qui attendent votre choix.")),
            ]),
            GuideSection(.setup, [
                .steps([
                    t("In Aurral, open Settings › Profile › Security & access and create a personal API key.", "Dans Aurral, ouvrez Settings › Profile › Security & access et créez une clé API personnelle."),
                    t("Paste it in PatchNode, with the HTTPS address of the service.", "Collez-la dans PatchNode, avec l’adresse HTTPS du service."),
                ]),
            ]),
            GuideSection(.rights, [
                .paragraph(t("Use the personal key of a user allowed to add albums. The server's own key is refused for requests, which belong to a user.", "Utilisez la clé personnelle d’un utilisateur autorisé à ajouter des albums. La clé du serveur est refusée pour les demandes, qui appartiennent à un utilisateur.")),
            ]),
            GuideSection(.reverseProxy, [
                .code("Domain Names:  aurral.example.com\nScheme:        http\nForward Host:  192.0.2.66\nForward Port:  3001"),
            ]),
            GuideSection(.verify, [
                .code("read -rs KEY\ncurl -sS -H \"X-Api-Key: $KEY\" https://aurral.example.com/api/requests/overview"),
                .paragraph(t("The answer lists the music being looked for.", "La réponse liste la musique en cours de recherche.")),
            ]),
        ],
        troubleshooting: []
    )

    static let plexGuide = Guide(
        topic: .service(.plex),
        title: t("Plex", "Plex"),
        summary: t("Your libraries, and launching their scan.", "Vos bibliothèques, et le lancement de leur analyse."),
        sections: [
            GuideSection(.purpose, [
                .paragraph(t("PatchNode lists the libraries of the server and can launch the scan of one of them, from the quick actions or from Shortcuts, when a new file doesn't show up.", "PatchNode liste les bibliothèques du serveur et peut lancer l’analyse de l’une d’elles, depuis les actions rapides ou Raccourcis, quand un nouveau fichier n’apparaît pas.")),
            ]),
            GuideSection(.setup, [
                .steps([
                    t("In Plex Web, open a film or an episode, then ⋯ › Get Info › View XML.", "Dans Plex Web, ouvrez un film ou un épisode, puis ⋯ › Obtenir des infos › Voir le XML."),
                    t("The address of the page that opens ends with X-Plex-Token= followed by the token: copy what comes after the equals sign.", "L’adresse de la page ouverte se termine par X-Plex-Token= suivi du jeton : copiez ce qui suit le signe égal."),
                    t("Paste the token in PatchNode, with the HTTPS address of your server.", "Collez le jeton dans PatchNode, avec l’adresse HTTPS de votre serveur."),
                ]),
            ]),
            GuideSection(.rights, [
                .warning(t("This token opens your Plex account: never share it. PatchNode keeps it in the Keychain, sends it in a header and never in an address. Signing out of all devices in Plex cancels it.", "Ce jeton ouvre votre compte Plex : ne le partagez jamais. PatchNode le garde dans le trousseau, l’envoie dans un en-tête et jamais dans une adresse. Déconnecter tous les appareils dans Plex l’annule.")),
            ]),
            GuideSection(.reverseProxy, [
                .code("Domain Names:  plex.example.com\nScheme:        http\nForward Host:  192.0.2.67\nForward Port:  32400"),
            ]),
            GuideSection(.verify, [
                .code("read -rs KEY\ncurl -sS -H \"X-Plex-Token: $KEY\" https://plex.example.com/library/sections"),
                .paragraph(t("The answer lists the libraries.", "La réponse liste les bibliothèques.")),
            ]),
        ],
        troubleshooting: []
    )
}
