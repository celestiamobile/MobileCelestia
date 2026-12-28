# Celestia for iOS/iPadOS/macOS

**Celestia main repository: https://github.com/CelestiaProject/Celestia**<br>

This is the repo that hosts Celestia for iOS/iPadOS and macOS, a real-time space simulation that lets you experience our universe in three dimensions.

Rendering uses ANGLE's Metal backend through OpenGL ES 3 on iOS, Mac Catalyst,
and macOS.
The project depends directly on the
[angle-apple](https://github.com/celestiamobile/angle-apple) Swift package and
uses the ANGLE variant of libepoxy from the prebuilt dependencies.
The asynchronous rendering controller, view, and executor are implemented in
`CelestiaCore/Rendering`; native OpenGL/OpenGL ES contexts are not supported.
These rendering classes are not exposed or compiled on visionOS.
The imported rendering implementation retains its
[MIT license](CelestiaCore/Rendering/AsyncGL-LICENSE).

## License

This program is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software Foundation;
either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT
ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS
FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details,
which you should have received along with this program (filename: COPYING).
If not, request a copy from:<br>
Free Software Foundation, Inc.<br>
59 Temple Place - Suite 330<br>
Boston, MA  02111-1307<br>
USA
