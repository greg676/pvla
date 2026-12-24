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

import sigrokdecode as srd


class Decoder(srd.Decoder):
	api_version = 3
	id = 'pvla_counter'
	name = 'PVLA counter'
	longname = 'PVLA packed 8-bit counter'
	desc = 'Show Parallel D0–D7 items as decimal and hex numbers.'
	license = 'gplv2+'
	inputs = ['parallel']
	outputs = []
	annotations = (
		('value', 'Value'),
	)
	annotation_rows = (
		('values', 'Values', (0,)),
	)

	def __init__(self):
		self.reset()

	def reset(self):
		pass

	def start(self):
		self.out_ann = self.register(srd.OUTPUT_ANN)

	def decode(self, ss, es, data):
		ptype, pdata = data
		if ptype != 'ITEM':
			return
		# libsigrokdecode 0.5.2 ITEM is an int; later trees use (value, bits).
		val = pdata[0] if isinstance(pdata, (tuple, list)) else pdata
		val = int(val) & 0xff
		self.put(ss, es, self.out_ann, [0, [
			'%u (0x%02x)' % (val, val),
			'%u' % val,
			'0x%02x' % val,
		]])
