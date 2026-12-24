import Foundation

/// A satellite's orbit, read from a two-line element set and carried forward with SGP4
/// (the near-Earth model, after Vallado et al., which is all a space station needs).
public struct Orbit: Sendable {
    public struct BadElements: Error {}

    public let number: Int
    public let epoch: Date
    private static let re = 6378.135, mu = 398600.8
    private static let j2 = 0.001082616, j3 = -0.00000253881, j4 = -0.00000165597
    private static let xke = 60 / (re * re * re / mu).squareRoot()

    private let bstar, inclo, nodeo, ecco, argpo, mo, no: Double
    private let simple: Bool
    private let con41, x1mth2, x7thm1, cc1, cc4, cc5, mdot, argpdot, nodedot, nodecf, omgcof, xmcof, t2cof: Double
    private let xlcof, aycof, delmo, sinmao, eta, d2, d3, d4, t3cof, t4cof, t5cof: Double

    public init(line1: String, line2: String) throws {
        let a = Array(line1.utf8), b = Array(line2.utf8)
        guard a.count >= 69, b.count >= 69, a[0] == UInt8(ascii: "1"), b[0] == UInt8(ascii: "2"),
              Self.checksum(a), Self.checksum(b) else { throw BadElements() }
        func text(_ line: [UInt8], _ from: Int, _ to: Int) -> String {
            String(decoding: line[from - 1..<to], as: UTF8.self).trimmingCharacters(in: .whitespaces)
        }
        func num(_ line: [UInt8], _ from: Int, _ to: Int) throws -> Double {
            guard let v = Double(text(line, from, to)), v.isFinite else { throw BadElements() }
            return v
        }
        /// " 12345-3" means 0.12345e-3.
        func packed(_ line: [UInt8], _ from: Int, _ to: Int) throws -> Double {
            let s = text(line, from, to)
            guard s.count >= 3, let exponent = Int(s.suffix(2)) else { throw BadElements() }
            var mantissa = s.dropLast(2)
            let negative = mantissa.first == "-"
            if mantissa.first == "-" || mantissa.first == "+" { mantissa = mantissa.dropFirst() }
            guard let m = Double("0." + mantissa) else { throw BadElements() }
            return (negative ? -m : m) * pow(10, Double(exponent))
        }
        guard let catalog = Int(text(a, 3, 7)), catalog == Int(text(b, 3, 7)) else { throw BadElements() }
        number = catalog
        let yy = try num(a, 19, 20), day = try num(a, 21, 32)
        let year = Int(yy) + (yy < 57 ? 2000 : 1900)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let newYear = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) else { throw BadElements() }
        epoch = newYear.addingTimeInterval((day - 1) * 86400)
        bstar = try packed(a, 54, 61)
        let rad = Double.pi / 180
        inclo = try num(b, 9, 16) * rad
        nodeo = try num(b, 18, 25) * rad
        ecco = try num(b, 27, 33) / 1e7
        argpo = try num(b, 35, 42) * rad
        mo = try num(b, 44, 51) * rad
        let kozai = try num(b, 53, 63) * 2 * .pi / 1440
        // Only low orbits: anything slower than 225 minutes needs the deep-space model.
        guard kozai > 2 * .pi / 225, ecco >= 0, ecco < 0.9 else { throw BadElements() }

        let re = Self.re, j2 = Self.j2, j3oj2 = Self.j3 / Self.j2, j4 = Self.j4, xke = Self.xke
        let eccsq = ecco * ecco, omeosq = 1 - eccsq, rteosq = omeosq.squareRoot()
        let cosio = cos(inclo), cosio2 = cosio * cosio, sinio = sin(inclo)
        let ak = pow(xke / kozai, 2.0 / 3)
        let d1 = 0.75 * j2 * (3 * cosio2 - 1) / (rteosq * omeosq)
        var del = d1 / (ak * ak)
        let adel = ak * (1 - del * del - del * (1.0 / 3 + 134 * del * del / 81))
        del = d1 / (adel * adel)
        no = kozai / (1 + del)

        let ao = pow(xke / no, 2.0 / 3), po = ao * omeosq, con42 = 1 - 5 * cosio2
        con41 = -con42 - 2 * cosio2
        let rp = ao * (1 - ecco)
        simple = rp < 220 / re + 1
        var sfour = 78 / re + 1, qzms24 = pow((120 - 78) / re, 4)
        let perigee = (rp - 1) * re
        if perigee < 156 {
            let s = perigee < 98 ? 20 : perigee - 78
            qzms24 = pow((120 - s) / re, 4)
            sfour = s / re + 1
        }
        let pinvsq = 1 / (po * po), tsi = 1 / (ao - sfour)
        eta = ao * ecco * tsi
        let etasq = eta * eta, eeta = ecco * eta, psisq = abs(1 - etasq)
        let coef = qzms24 * pow(tsi, 4), coef1 = coef / pow(psisq, 3.5)
        let cc2 = coef1 * no * (ao * (1 + 1.5 * etasq + eeta * (4 + etasq)) + 0.375 * j2 * tsi / psisq * con41 * (8 + 3 * etasq * (8 + etasq)))
        cc1 = bstar * cc2
        let cc3 = ecco > 1e-4 ? -2 * coef * tsi * j3oj2 * no * sinio / ecco : 0
        x1mth2 = 1 - cosio2
        cc4 = 2 * no * coef1 * ao * omeosq * (eta * (2 + 0.5 * etasq) + ecco * (0.5 + 2 * etasq)
            - j2 * tsi / (ao * psisq) * (-3 * con41 * (1 - 2 * eeta + etasq * (1.5 - 0.5 * eeta))
            + 0.75 * x1mth2 * (2 * etasq - eeta * (1 + etasq)) * cos(2 * argpo)))
        cc5 = 2 * coef1 * ao * omeosq * (1 + 2.75 * (etasq + eeta) + eeta * etasq)
        let cosio4 = cosio2 * cosio2
        let temp1 = 1.5 * j2 * pinvsq * no, temp2 = 0.5 * temp1 * j2 * pinvsq, temp3 = -0.46875 * j4 * pinvsq * pinvsq * no
        mdot = no + 0.5 * temp1 * rteosq * con41 + 0.0625 * temp2 * rteosq * (13 - 78 * cosio2 + 137 * cosio4)
        argpdot = -0.5 * temp1 * con42 + 0.0625 * temp2 * (7 - 114 * cosio2 + 395 * cosio4) + temp3 * (3 - 36 * cosio2 + 49 * cosio4)
        let xhdot1 = -temp1 * cosio
        nodedot = xhdot1 + (0.5 * temp2 * (4 - 19 * cosio2) + 2 * temp3 * (3 - 7 * cosio2)) * cosio
        omgcof = bstar * cc3 * cos(argpo)
        xmcof = ecco > 1e-4 ? -(2.0 / 3) * coef * bstar / eeta : 0
        nodecf = 3.5 * omeosq * xhdot1 * cc1
        t2cof = 1.5 * cc1
        xlcof = -0.25 * j3oj2 * sinio * (3 + 5 * cosio) / (abs(cosio + 1) > 1.5e-12 ? 1 + cosio : 1.5e-12)
        aycof = -0.5 * j3oj2 * sinio
        delmo = pow(1 + eta * cos(mo), 3)
        sinmao = sin(mo)
        x7thm1 = 7 * cosio2 - 1
        let cc1sq = cc1 * cc1
        let dd2 = 4 * ao * tsi * cc1sq
        let temp = dd2 * tsi * cc1 / 3
        let dd3 = (17 * ao + sfour) * temp
        let dd4 = 0.5 * temp * ao * tsi * (221 * ao + 31 * sfour) * cc1
        d2 = dd2; d3 = dd3; d4 = dd4
        t3cof = dd2 + 2 * cc1sq
        t4cof = 0.25 * (3 * dd3 + cc1 * (12 * dd2 + 10 * cc1sq))
        t5cof = 0.2 * (3 * dd4 + 12 * cc1 * dd3 + 6 * dd2 * dd2 + 15 * cc1sq * (2 * dd2 + cc1sq))
    }

    private static func checksum(_ line: [UInt8]) -> Bool {
        let sum = line[0..<68].reduce(0) { total, c in
            if c >= 48 && c <= 57 { return total + Int(c - 48) }
            return total + (c == UInt8(ascii: "-") ? 1 : 0)
        }
        return line[68] == UInt8(48 + sum % 10)
    }

    /// Position in kilometres in SGP4's frame (TEME), or nil once the model breaks down.
    public func position(at date: Date) -> (x: Double, y: Double, z: Double)? {
        let t = date.timeIntervalSince(epoch) / 60, turn = 2 * Double.pi
        let xmdf = mo + mdot * t, argpdf = argpo + argpdot * t, nodedf = nodeo + nodedot * t
        var argpm = argpdf, mm = xmdf
        let t2 = t * t
        var nodem = nodedf + nodecf * t2, tempa = 1 - cc1 * t, tempe = bstar * cc4 * t, templ = t2cof * t2
        if !simple {
            let temp = omgcof * t + xmcof * (pow(1 + eta * cos(xmdf), 3) - delmo)
            mm = xmdf + temp
            argpm = argpdf - temp
            let t3 = t2 * t, t4 = t3 * t
            tempa -= d2 * t2 + d3 * t3 + d4 * t4
            tempe += bstar * cc5 * (sin(mm) - sinmao)
            templ += t3cof * t3 + t4 * (t4cof + t * t5cof)
        }
        let am = pow(Self.xke / no, 2.0 / 3) * tempa * tempa
        var em = ecco - tempe
        guard em < 1, em > -0.001, am > 0.95 else { return nil }
        em = max(em, 1e-6)
        mm += no * templ
        let xlm = (mm + argpm + nodem).truncatingRemainder(dividingBy: turn)
        nodem = nodem.truncatingRemainder(dividingBy: turn)
        argpm = argpm.truncatingRemainder(dividingBy: turn)
        mm = (xlm - argpm - nodem).truncatingRemainder(dividingBy: turn)

        let axnl = em * cos(argpm)
        var temp = 1 / (am * (1 - em * em))
        let aynl = em * sin(argpm) + temp * aycof
        let xl = mm + argpm + nodem + temp * xlcof * axnl
        let u = (xl - nodem).truncatingRemainder(dividingBy: turn)
        var eo1 = u, step = 1.0, sine = 0.0, cose = 0.0, tries = 0
        while abs(step) >= 1e-12 && tries < 10 {
            sine = sin(eo1); cose = cos(eo1)
            step = (u - aynl * cose + axnl * sine - eo1) / (1 - cose * axnl - sine * aynl)
            step = max(-0.95, min(0.95, step))
            eo1 += step
            tries += 1
        }
        let ecose = axnl * cose + aynl * sine, esine = axnl * sine - aynl * cose
        let el2 = axnl * axnl + aynl * aynl, pl = am * (1 - el2)
        guard pl >= 0 else { return nil }
        let rl = am * (1 - ecose), betal = (1 - el2).squareRoot()
        temp = esine / (1 + betal)
        let sinu = am / rl * (sine - aynl - axnl * temp), cosu = am / rl * (cose - axnl + aynl * temp)
        var su = atan2(sinu, cosu)
        let sin2u = 2 * cosu * sinu, cos2u = 1 - 2 * sinu * sinu
        let temp1 = 0.5 * Self.j2 / pl, temp2 = temp1 / pl
        let mrt = rl * (1 - 1.5 * temp2 * betal * con41) + 0.5 * temp1 * x1mth2 * cos2u
        guard mrt >= 1 else { return nil }
        su -= 0.25 * temp2 * x7thm1 * sin2u
        let cosio = cos(inclo), sinio = sin(inclo)
        let node = nodem + 1.5 * temp2 * cosio * sin2u
        let inc = inclo + 1.5 * temp2 * cosio * sinio * cos2u
        let sinsu = sin(su), cossu = cos(su), snod = sin(node), cnod = cos(node)
        let r = mrt * Self.re
        return (r * (-snod * cos(inc) * sinsu + cnod * cossu), r * (cnod * cos(inc) * sinsu + snod * cossu), r * sin(inc) * sinsu)
    }
}
