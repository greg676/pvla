##
## This file is part of the libsigrokdecode project.
##
## Copyright (C) 2026 Gregory Jackson
##
## This program is free software; you can redistribute it and/or modify
## it under the terms of the GNU General Public License as published by
## the Free Software Foundation; either version 2 of the License, or
## (at your option) any later version.
##
## This program is distributed in the hope that it will be useful,
## but WITHOUT ANY WARRANTY; without even the implied warranty of
## MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
## GNU General Public License for more details.
##
## You should have received a copy of the GNU General Public License
## along with this program; if not, see <http://www.gnu.org/licenses/>.
##

'''
Stacked on stock PulseView 0.4.2 Parallel (D0–D7, CLK unused).

Annotates each Parallel ITEM as decimal and hex so the FPGA packed
counter shows as numbers (0, 1, 2, … / 0x00, 0x01, 0x02, …).
'''

from .pd import Decoder
