import Foundation

/// The line of a GPX file: its track points, else its route points. Names, times, heights and all else are not read.
public enum GPXFile {
    static let largest = 10_000_000

    /// All its points: `RunRoute.gpx` makes the line short enough.
    public static func read(_ data: Data) throws -> [RoutePoint] {
        guard data.count <= largest else { throw DraftProblem(message: tr("That file is too large")) }
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        // no GPX file has a DOCTYPE, and that is where entities are declared
        guard data.range(of: Data("<!DOCTYPE".utf8)) == nil, parser.parse(), reader.isGPX else { throw DraftProblem(message: tr("That is not a GPX file")) }
        let points = reader.track.isEmpty ? reader.route : reader.track
        guard points.count >= 2 else { throw DraftProblem(message: tr("That file has no route in it")) }
        return points
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var isGPX = false, track: [RoutePoint] = [], route: [RoutePoint] = []
        private var isFirst = true

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if isFirst {
                (isFirst, isGPX) = (false, name == "gpx")
                if !isGPX { parser.abortParsing() }
                return
            }
            guard name == "trkpt" || name == "rtept",
                  let latitude = attributes["lat"].flatMap(Double.init), (-90...90).contains(latitude),
                  let longitude = attributes["lon"].flatMap(Double.init), (-180...180).contains(longitude) else { return }
            if name == "trkpt" { track.append(RoutePoint(latitude, longitude)) } else { route.append(RoutePoint(latitude, longitude)) }
        }

        // The same for a file that is not UTF-8: entities could blow up in memory or point at other files.
        func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { parser.abortParsing() }
        func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { parser.abortParsing() }
    }
}
