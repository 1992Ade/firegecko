// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import UIKit

// This class contains Nova colors referenced in
// https://www.figma.com/design/13nzUgAKwSiWeqvyWnp2KY/branch/XrQf2Lqhpi2s5N03lTtJ5h/iOS-Library--2025-?node-id=12098-204
// These should never be called directly; they should only be used from a Nova theme.
final class NovaColors {
    // MARK: - Black & White
    static let Black = UIColor(rgb: 0x000000)
    static let White = UIColor(rgb: 0xffffff)

    // MARK: - Gray
    static let Gray0 = UIColor(rgb: 0xfcfbff)
    static let Gray5 = UIColor(rgb: 0xf7f6fb)
    static let Gray10 = UIColor(rgb: 0xefedf2)
    static let Gray15 = UIColor(rgb: 0xe3e2e7)
    static let Gray20 = UIColor(rgb: 0xd6d5da)
    static let Gray25 = UIColor(rgb: 0xc7c6cb)
    static let Gray30 = UIColor(rgb: 0xb7b6ba)
    static let Gray35 = UIColor(rgb: 0xa6a4a9)
    static let Gray40 = UIColor(rgb: 0x949297)
    static let Gray45 = UIColor(rgb: 0x817f84)
    static let Gray50 = UIColor(rgb: 0x67666a)
    static let Gray55 = UIColor(rgb: 0x515054)
    static let Gray60 = UIColor(rgb: 0x3f3e42)
    static let Gray65 = UIColor(rgb: 0x312f33)
    static let Gray70 = UIColor(rgb: 0x252428)
    static let Gray75 = UIColor(rgb: 0x1d1b1f)
    static let Gray80 = UIColor(rgb: 0x171519)
    static let Gray85 = UIColor(rgb: 0x131215)
    static let Gray90 = UIColor(rgb: 0x121114)

    // MARK: - Violet Desaturated
    static let VioletDesaturated0 = UIColor(rgb: 0xf0f3f8)
    static let VioletDesaturated10 = UIColor(rgb: 0xdce4f2)
    static let VioletDesaturated20 = UIColor(rgb: 0xc1cfe4)
    static let VioletDesaturated30 = UIColor(rgb: 0xa3b7d2)
    static let VioletDesaturated40 = UIColor(rgb: 0x849bbd)
    static let VioletDesaturated50 = UIColor(rgb: 0x667f9f)
    static let VioletDesaturated60 = UIColor(rgb: 0x4a627d)
    static let VioletDesaturated70 = UIColor(rgb: 0x31465f)
    static let VioletDesaturated80 = UIColor(rgb: 0x1d2d44)
    static let VioletDesaturated90 = UIColor(rgb: 0x0e1830)

    // MARK: - Violet
    static let Violet0 = UIColor(rgb: 0xe6f1ff)
    static let Violet10 = UIColor(rgb: 0xcfe3ff)
    static let Violet20 = UIColor(rgb: 0xa8cdff)
    static let Violet30 = UIColor(rgb: 0x7ab3ff)
    static let Violet40 = UIColor(rgb: 0x4a94f5)
    static let Violet50 = UIColor(rgb: 0x1f74e0)
    static let Violet60 = UIColor(rgb: 0x0c58b8)
    static let Violet70 = UIColor(rgb: 0x0a4290)
    static let Violet80 = UIColor(rgb: 0x0a2e66)
    static let Violet90 = UIColor(rgb: 0x081c40)

    // MARK: - Purple
    static let Purple0 = UIColor(rgb: 0xe6f1ff)
    static let Purple10 = UIColor(rgb: 0xcfe3ff)
    static let Purple20 = UIColor(rgb: 0xa8cdff)
    static let Purple30 = UIColor(rgb: 0x7ab3ff)
    static let Purple40 = UIColor(rgb: 0x4a94f5)
    static let Purple50 = UIColor(rgb: 0x1f74e0)
    static let Purple60 = UIColor(rgb: 0x0c58b8)
    static let Purple70 = UIColor(rgb: 0x0a4290)
    static let Purple80 = UIColor(rgb: 0x0a2e66)
    static let Purple90 = UIColor(rgb: 0x081c40)

    // MARK: - Pink
    static let Pink0 = UIColor(rgb: 0xeefce0)
    static let Pink10 = UIColor(rgb: 0xd8f7b8)
    static let Pink20 = UIColor(rgb: 0xbdef8a)
    static let Pink30 = UIColor(rgb: 0x9fe35c)
    static let Pink40 = UIColor(rgb: 0x84d43a)
    static let Pink50 = UIColor(rgb: 0x5fb52c)
    static let Pink60 = UIColor(rgb: 0x438c22)
    static let Pink70 = UIColor(rgb: 0x2f661a)
    static let Pink80 = UIColor(rgb: 0x1e4312)
    static let Pink90 = UIColor(rgb: 0x10240a)

    // MARK: - Red
    static let Red0 = UIColor(rgb: 0xffebe6)
    static let Red10 = UIColor(rgb: 0xffd0d7)
    static let Red20 = UIColor(rgb: 0xffa9b5)
    static let Red30 = UIColor(rgb: 0xff8090)
    static let Red40 = UIColor(rgb: 0xeb526b)
    static let Red50 = UIColor(rgb: 0xc52d4f)
    static let Red60 = UIColor(rgb: 0x961e3d)
    static let Red70 = UIColor(rgb: 0x69172d)
    static let Red80 = UIColor(rgb: 0x42121f)
    static let Red90 = UIColor(rgb: 0x211014)

    // MARK: - Orange
    static let Orange0 = UIColor(rgb: 0xfff8db)
    static let Orange10 = UIColor(rgb: 0xffefad)
    static let Orange20 = UIColor(rgb: 0xffe27a)
    static let Orange30 = UIColor(rgb: 0xffd24a)
    static let Orange40 = UIColor(rgb: 0xffc21f)
    static let Orange50 = UIColor(rgb: 0xf0a800)
    static let Orange60 = UIColor(rgb: 0xc28500)
    static let Orange70 = UIColor(rgb: 0x8f6100)
    static let Orange80 = UIColor(rgb: 0x5c3e00)
    static let Orange90 = UIColor(rgb: 0x2e1f00)

    // MARK: - Yellow
    static let Yellow0 = UIColor(rgb: 0xfff9e2)
    static let Yellow10 = UIColor(rgb: 0xfae2a7)
    static let Yellow20 = UIColor(rgb: 0xf6c465)
    static let Yellow30 = UIColor(rgb: 0xf0a000)
    static let Yellow40 = UIColor(rgb: 0xd7800e)
    static let Yellow50 = UIColor(rgb: 0xb26100)
    static let Yellow60 = UIColor(rgb: 0x854800)
    static let Yellow70 = UIColor(rgb: 0x5f3100)
    static let Yellow80 = UIColor(rgb: 0x3e1d00)
    static let Yellow90 = UIColor(rgb: 0x270f00)

    // MARK: - Green
    static let Green0 = UIColor(rgb: 0xe8f7e5)
    static let Green10 = UIColor(rgb: 0xb8eed9)
    static let Green20 = UIColor(rgb: 0x7fddbd)
    static let Green30 = UIColor(rgb: 0x2dc79e)
    static let Green40 = UIColor(rgb: 0x00ab81)
    static let Green50 = UIColor(rgb: 0x008865)
    static let Green60 = UIColor(rgb: 0x06674b)
    static let Green70 = UIColor(rgb: 0x004933)
    static let Green80 = UIColor(rgb: 0x003020)
    static let Green90 = UIColor(rgb: 0x001e12)

    // MARK: - Cyan
    static let Cyan0 = UIColor(rgb: 0xe7f5f7)
    static let Cyan10 = UIColor(rgb: 0xbae9f3)
    static let Cyan20 = UIColor(rgb: 0x85d6e9)
    static let Cyan30 = UIColor(rgb: 0x41bdda)
    static let Cyan40 = UIColor(rgb: 0x00a1c7)
    static let Cyan50 = UIColor(rgb: 0x0a809f)
    static let Cyan60 = UIColor(rgb: 0x066077)
    static let Cyan70 = UIColor(rgb: 0x034554)
    static let Cyan80 = UIColor(rgb: 0x002d38)
    static let Cyan90 = UIColor(rgb: 0x011c23)

    // MARK: - Blue
    static let Blue0 = UIColor(rgb: 0xe1f5ff)
    static let Blue10 = UIColor(rgb: 0xbae5ff)
    static let Blue20 = UIColor(rgb: 0x95cbfe)
    static let Blue30 = UIColor(rgb: 0x70abff)
    static let Blue40 = UIColor(rgb: 0x5583ff)
    static let Blue50 = UIColor(rgb: 0x455fe7)
    static let Blue60 = UIColor(rgb: 0x3246b0)
    static let Blue70 = UIColor(rgb: 0x23327b)
    static let Blue80 = UIColor(rgb: 0x17214c)
    static let Blue90 = UIColor(rgb: 0x111524)
}
