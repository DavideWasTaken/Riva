import Foundation
import Darwin

// Only stable categories and numeric codes belong in the library. NSError.userInfo
// and localizedDescription can contain a signed URL, a search term or server text.
enum SourceError: Error, Equatable, Codable {
    case invalid, oversized, unavailable, unsupported, http(Int), network(Int)
    case localAddress, redirect, emptyCatalog, verification, parse, attachment
    case webOnly, protectedMedia, missingMediaURL, unplayable, format
    case embeddedHTTP(Int), embeddedUnavailable, embeddedNotReady, embeddedNotRequested, deferredPlayer

    var offersPlayer: Bool {
        switch self {
        case .embeddedUnavailable, .missingMediaURL, .webOnly, .deferredPlayer: return true
        default: return false
        }
    }

    static func capture(_ error: Error) -> Self {
        if let source = error as? Self { return source }
        if let network = error as? URLError { return .network(network.errorCode) }
        return .unavailable
    }

    var cancelled: Bool { self == .network(URLError.cancelled.rawValue) }
}

extension Language {
    func playbackError(_ error: Error) -> String {
        switch SourceError.capture(error) {
        case .network(let code):
            switch URLError.Code(rawValue:code) {
            case .notConnectedToInternet:
                return self("Sei offline. Controlla la connessione.", "You’re offline. Check your connection.")
            case .networkConnectionLost:
                return self("Connessione interrotta. Riprova.", "Connection lost. Try again.")
            case .timedOut:
                return self("La sorgente non ha risposto in tempo.", "The source took too long to respond.")
            case .cannotFindHost, .dnsLookupFailed:
                return self("Il DNS non ha trovato l’indirizzo della sorgente.", "DNS could not find the source address.")
            case .cannotConnectToHost:
                return self("Impossibile connettersi al server.", "Can’t connect to the server.")
            case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
                 .serverCertificateHasBadDate, .serverCertificateNotYetValid:
                return self("Il certificato della sorgente non è valido. Connessione interrotta.",
                            "The source’s certificate is invalid. Connection stopped.")
            case .secureConnectionFailed, .appTransportSecurityRequiresSecureConnection:
                return self("Impossibile stabilire una connessione HTTPS sicura.",
                            "Can’t establish a secure HTTPS connection.")
            default:
                return self("Errore di rete (\(code)).", "Network error (\(code)).")
            }
        case .localAddress:
            return self("Il DNS ha restituito un indirizzo locale o riservato. Riva ha fermato la richiesta.",
                        "DNS returned a local or reserved address. Riva stopped the request.")
        case .redirect:
            return self("Reindirizzamento non valido o ripetuto.", "Invalid or repeated redirect.")
        case .verification:
            return self("Il sito richiede una verifica interattiva. Riva non può completarla.",
                        "The site requires an interactive check that Riva can’t complete.")
        case .attachment:
            return self("Il sito propone un download. Riva lo ha interrotto.",
                        "The site offered a download. Riva stopped it.")
        case .emptyCatalog:
            return self("Pagina ricevuta, ma senza titoli o ricerca riconoscibili.",
                        "Page received, but no titles or search form were recognized.")
        case .parse:
            return self("Riva non è riuscita a leggere il formato della pagina.",
                        "Riva couldn’t read the page format.")
        case .invalid:
            return self("L’indirizzo non è un link HTTPS valido.", "This is not a valid HTTPS address.")
        case .oversized:
            return self("La pagina supera il limite di 3 MB.", "The page exceeds the 3 MB limit.")
        case .unavailable:
            return self("La sorgente non è disponibile.", "The source is unavailable.")
        case .unsupported:
            return self("Riva non ha trovato un video compatibile per questo titolo.",
                        "Riva couldn’t find a compatible video for this title.")
        case .missingMediaURL:
            return self("La pagina contiene un lettore, ma non espone un link video HTTPS compatibile.",
                        "The page has a player, but it exposes no compatible HTTPS video link.")
        case .protectedMedia:
            return self("Il video è protetto. Usa il lettore del servizio.",
                        "This video is protected. Use the service’s player.")
        case .embeddedHTTP(let code):
            if code == 403 || code == 401 {
                return self("Il lettore esterno ha negato l’accesso (HTTP \(code)). Prova un’altra sorgente.",
                            "The embedded player denied access (HTTP \(code)). Try another source.")
            }
            return self("Il lettore esterno ha restituito un errore (HTTP \(code)).",
                        "The embedded player returned an error (HTTP \(code)).")
        case .embeddedUnavailable:
            return self("Il lettore si è caricato, ma Riva non ha trovato un link video diretto.",
                        "The player loaded, but Riva couldn’t find a direct video link.")
        case .embeddedNotRequested:
            return self("La pagina non ha avviato il lettore previsto. Riprova per aggiornare la scheda.",
                        "The page didn’t open the expected player. Retry to refresh the title.")
        case .deferredPlayer:
            return self("Questa pagina carica il lettore su richiesta.",
                        "This page loads its player on demand.")
        case .embeddedNotReady:
            return self("Riva non è riuscita ad aprire il lettore esterno. Riprova più tardi.",
                        "Riva couldn’t open the embedded player. Try again later.")
        case .webOnly:
            return self("Il video è legato al lettore web e non ha un link diretto utilizzabile.",
                        "This video depends on the web player and has no usable direct link.")
        case .format:
            return self("Il lettore non riesce a decodificare il formato del video.",
                        "The player can’t decode this video format.")
        case .unplayable:
            return self("Il lettore non è riuscito ad aprire il video. Prova un altro link.",
                        "The player couldn’t open the video. Try another link.")
        case .http(let code):
            let message: String
            switch code {
            case 401: message = self("La sorgente richiede l’accesso.", "The source requires sign-in.")
            case 403: message = self("La sorgente ha negato l’accesso.", "The source denied access.")
            case 404, 410: message = self("Contenuto non trovato.", "Content not found.")
            case 429: message = self("Troppe richieste. Riprova tra poco.", "Too many requests. Try again shortly.")
            case 451: message = self("Contenuto non disponibile per motivi legali.", "Unavailable for legal reasons.")
            case 500...599: message = self("Errore del server. Riprova più tardi.", "Server error. Try again later.")
            default: message = self("La sorgente ha restituito un errore.", "The source returned an error.")
            }
            return "HTTP \(code) · " + message
        }
    }
}

// Check the system resolver on the device. Never substitute a different resolver
// or relax URLSession trust. This preflight doesn't pin addresses for WebKit or AVKit.
enum Destination {
    static func check(_ url: URL) async throws {
        guard let host = webURL(url.absoluteString)?.host else { throw SourceError.invalid }
        try Task.checkCancellation()
        #if DEBUG && targetEnvironment(simulator)
        if await WebVideoProbe.testing { return }
        #endif
        let issue: SourceError? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos:.userInitiated).async {
                continuation.resume(returning:lookup(host))
            }
        }
        try Task.checkCancellation()
        if let issue { throw issue }
    }

    private static func lookup(_ host: String) -> SourceError? {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var first: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host,nil,&hints,&first)
        guard status == 0, let head = first else {
            return .network(status == EAI_AGAIN ? URLError.dnsLookupFailed.rawValue : URLError.cannotFindHost.rawValue)
        }
        defer { freeaddrinfo(head) }
        var entry = first
        while let current = entry?.pointee {
            entry = current.ai_next
            guard let address = current.ai_addr else { return .localAddress }
            switch current.ai_family {
            case AF_INET:
                let ip = UnsafeRawPointer(address).load(as:sockaddr_in.self).sin_addr
                if !withUnsafeBytes(of:ip, { isPublic(Array($0)) }) { return .localAddress }
            case AF_INET6:
                let ip = UnsafeRawPointer(address).load(as:sockaddr_in6.self).sin6_addr
                if !withUnsafeBytes(of:ip, { isPublic(Array($0)) }) { return .localAddress }
            default: return .localAddress
            }
        }
        return nil
    }

    static func isPublic(_ bytes: [UInt8]) -> Bool {
        if bytes.count == 16 {
            if bytes.prefix(10).allSatisfy({ $0 == 0 }) && bytes[10] == 255 && bytes[11] == 255 {
                return isPublic(Array(bytes.suffix(4)))
            }
            // IPv4 translation on IPv6-only networks.
            if bytes.starts(with:[0,100,255,155]) && bytes[4..<12].allSatisfy({ $0 == 0 }) {
                return isPublic(Array(bytes.suffix(4)))
            }
            return bytes[0] & 0xe0 == 0x20 && !bytes.starts(with:[0x20,0x01,0x0d,0xb8])
        }
        guard bytes.count == 4 else { return false }
        let a = bytes[0], b = bytes[1], c = bytes[2]
        return !(a == 0 || a == 10 || a == 127 || a >= 224 ||
                 (a == 100 && (64...127).contains(b)) || (a == 169 && b == 254) ||
                 (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) ||
                 (a == 192 && b == 0 && (c == 0 || c == 2)) ||
                 (a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100))) ||
                 (a == 203 && b == 0 && c == 113))
    }
}
