// Port of `cleanDisplayName` in LinkModels.kt.

/// Bounds an already-decoded name for display: at most 60 characters (code points,
/// combining marks not counted), or nil when nothing printable is left.
///
/// Walks Unicode scalars, as the Kotlin code walks code points, so characters outside the
/// BMP (tag characters, emoji) are judged whole. Control and format characters (bidi
/// overrides, zero-width and tag marks) are dropped; every kind of space (no-break,
/// Braille blank included) becomes one plain space; combining marks are capped at two per
/// character, so a name cannot stack marks over neighbouring lines (e.g. the pairing
/// address).
///
/// The Java predicates map onto `Unicode.Scalar.Properties.generalCategory` as follows:
/// - `Character.getType == FORMAT` is `.format` (Cf);
/// - `Character.isISOControl` is U+0000–U+001F and U+007F–U+009F (exactly Cc);
/// - `Character.isSpaceChar` is `.spaceSeparator`, `.lineSeparator` or
///   `.paragraphSeparator`; `Character.isWhitespace` adds only ISO controls to that set,
///   which are already covered;
/// - `NON_SPACING_MARK` / `ENCLOSING_MARK` are `.nonspacingMark` / `.enclosingMark`.
///
/// Differences from the JVM: categories come from the Swift runtime's Unicode tables,
/// which may be a newer Unicode version than the JVM's, so a character assigned after the
/// JVM's version can be classified differently. Lone surrogates (dropped on Android as
/// `SURROGATE`) cannot occur in a Swift string. On Android they reach this function only
/// from a JSON `\uD800`-style escape; the Swift JSON reader turns such an escape into
/// U+FFFD, which is shown like any other symbol. Percent-encoded surrogate bytes
/// (`%ED%A0%80`) become U+FFFD on both platforms.
public func cleanDisplayName(_ raw: String) -> String? {
    var out = String.UnicodeScalarView()
    var marks = 0
    var count = 0
    var scalars = raw.unicodeScalars.makeIterator()
    while count < 60, let scalar = scalars.next() {
        let category = scalar.properties.generalCategory
        switch category {
        case .format, .surrogate:
            continue
        case _ where isDisplaySpace(scalar, category):
            if let last = out.last, last != " " {
                out.append(" ")
                count += 1
            }
            marks = 0
        case .nonspacingMark, .enclosingMark:
            if marks < 2, let last = out.last, last != " " {
                out.append(scalar)
                marks += 1
            }
        default:
            out.append(scalar)
            count += 1
            marks = 0
        }
    }
    let text = ModelsCompat.trim(String(out))
    return text.isEmpty ? nil : text
}

/// `isISOControl || isWhitespace || isSpaceChar || cp == 0x2800`.
private func isDisplaySpace(_ scalar: Unicode.Scalar, _ category: Unicode.GeneralCategory) -> Bool {
    switch scalar.value {
    case 0x00...0x1F, 0x7F...0x9F, 0x2800: return true
    default: break
    }
    switch category {
    case .spaceSeparator, .lineSeparator, .paragraphSeparator: return true
    default: return false
    }
}
