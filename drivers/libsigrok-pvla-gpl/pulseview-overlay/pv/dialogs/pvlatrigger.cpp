#include "pvlatrigger.hpp"

#include <QComboBox>
#include <QDialogButtonBox>
#include <QDir>
#include <QFile>
#include <QFormLayout>
#include <QGridLayout>
#include <QHBoxLayout>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLabel>
#include <QLineEdit>
#include <QMessageBox>
#include <QSlider>
#include <QStackedWidget>
#include <QStandardPaths>
#include <QVBoxLayout>

namespace pv {
namespace dialogs {

namespace {

int clamp_u8(int n)
{
	if (n < 0)
		return 0;
	if (n > 255)
		return 255;
	return n;
}

QWidget *hex_dec_page(const QString &caption, QLineEdit *hex, QLineEdit *dec)
{
	QWidget *w = new QWidget;
	QGridLayout *g = new QGridLayout(w);
	g->addWidget(new QLabel(caption), 0, 0, 1, 4);
	g->addWidget(new QLabel(QStringLiteral("Hex")), 1, 0);
	g->addWidget(hex, 1, 1);
	g->addWidget(new QLabel(QStringLiteral("Decimal")), 1, 2);
	g->addWidget(dec, 1, 3);
	g->addWidget(new QLabel(QStringLiteral(
		"Hex 0x54 = decimal 84. Decimal 54 = hex 0x36.")), 2, 0, 1, 4);
	g->setColumnStretch(1, 1);
	g->setColumnStretch(3, 1);
	return w;
}

void set_pair(QLineEdit *hex, QLineEdit *dec, int n)
{
	n = clamp_u8(n);
	hex->setText(QStringLiteral("0x%1").arg(n, 2, 16, QLatin1Char('0')).toUpper().replace(
		QStringLiteral("0X"), QStringLiteral("0x")));
	dec->setText(QString::number(n));
}

QJsonObject u8_obj(int n)
{
	n = clamp_u8(n);
	QJsonObject o;
	o.insert(QStringLiteral("value"), n);
	o.insert(QStringLiteral("hex"), QStringLiteral("0x%1").arg(n, 2, 16, QLatin1Char('0')).toUpper().replace(
		QStringLiteral("0X"), QStringLiteral("0x")));
	o.insert(QStringLiteral("decimal"), n);
	return o;
}

int u8_from_json(const QJsonValue &v, int fallback)
{
	if (v.isObject()) {
		const QJsonObject o = v.toObject();
		if (o.contains(QStringLiteral("value")))
			return clamp_u8(o.value(QStringLiteral("value")).toInt(fallback));
		if (o.contains(QStringLiteral("decimal")))
			return clamp_u8(o.value(QStringLiteral("decimal")).toInt(fallback));
		if (o.contains(QStringLiteral("hex"))) {
			bool ok = false;
			const int n = o.value(QStringLiteral("hex")).toString().toInt(&ok, 0);
			if (ok)
				return clamp_u8(n);
		}
	} else if (v.isDouble()) {
		return clamp_u8(v.toInt(fallback));
	} else if (v.isString()) {
		bool ok = false;
		const int n = v.toString().toInt(&ok, 0);
		if (ok)
			return clamp_u8(n);
	}
	return clamp_u8(fallback);
}

} // namespace

PvlaTrigger::PvlaTrigger(QWidget *parent) :
	QDialog(parent),
	protocol_(new QComboBox(this)),
	pages_(new QStackedWidget(this)),
	pat_hex_(new QLineEdit(this)),
	pat_dec_(new QLineEdit(this)),
	i2c_addr_hex_(new QLineEdit(this)),
	i2c_addr_dec_(new QLineEdit(this)),
	i2c_data_hex_(new QLineEdit(this)),
	i2c_data_dec_(new QLineEdit(this)),
	spi_hex_(new QLineEdit(this)),
	spi_dec_(new QLineEdit(this)),
	uart_hex_(new QLineEdit(this)),
	uart_dec_(new QLineEdit(this)),
	uart_pin_(new QComboBox(this)),
	par_hex_(new QLineEdit(this)),
	par_dec_(new QLineEdit(this)),
	trigger_line_(new QSlider(Qt::Horizontal, this)),
	trigger_line_lbl_(new QLabel(this)),
	syncing_(false)
{
	setWindowTitle(tr("PVLA pattern / decoder trigger"));
	setWindowFlags(windowFlags() | Qt::Tool);
	setModal(false);

	protocol_->addItem(tr("pattern (8-bit packed D0–D7)"), QStringLiteral("pattern"));
	protocol_->addItem(tr("i2c (address AND data)"), QStringLiteral("i2c"));
	protocol_->addItem(tr("spi"), QStringLiteral("spi"));
	protocol_->addItem(tr("uart"), QStringLiteral("uart"));
	protocol_->addItem(tr("parallel"), QStringLiteral("parallel"));

	uart_pin_->addItem(QStringLiteral("rx"));
	uart_pin_->addItem(QStringLiteral("tx"));

	pages_->addWidget(hex_dec_page(
		tr("Any 8-bit value on the packed Parallel bus (1 byte/sample)."),
		pat_hex_, pat_dec_));

	QWidget *i2c = new QWidget;
	QGridLayout *ig = new QGridLayout(i2c);
	ig->addWidget(new QLabel(tr("I2C address AND data (stock I2C PD).")), 0, 0, 1, 4);
	ig->addWidget(new QLabel(tr("Address hex")), 1, 0);
	ig->addWidget(i2c_addr_hex_, 1, 1);
	ig->addWidget(new QLabel(tr("Decimal")), 1, 2);
	ig->addWidget(i2c_addr_dec_, 1, 3);
	ig->addWidget(new QLabel(tr("Data hex")), 2, 0);
	ig->addWidget(i2c_data_hex_, 2, 1);
	ig->addWidget(new QLabel(tr("Decimal")), 2, 2);
	ig->addWidget(i2c_data_dec_, 2, 3);
	pages_->addWidget(i2c);

	pages_->addWidget(hex_dec_page(
		tr("SPI data byte (stock SPI PD)."), spi_hex_, spi_dec_));

	QWidget *uart = new QWidget;
	QGridLayout *ug = new QGridLayout(uart);
	ug->addWidget(new QLabel(tr("UART data byte (stock UART PD).")), 0, 0, 1, 4);
	ug->addWidget(new QLabel(tr("Hex")), 1, 0);
	ug->addWidget(uart_hex_, 1, 1);
	ug->addWidget(new QLabel(tr("Decimal")), 1, 2);
	ug->addWidget(uart_dec_, 1, 3);
	ug->addWidget(new QLabel(tr("Pin")), 2, 0);
	ug->addWidget(uart_pin_, 2, 1);
	pages_->addWidget(uart);

	pages_->addWidget(hex_dec_page(
		tr("Parallel 8-bit value (stock Parallel PD, D0–D7)."),
		par_hex_, par_dec_));

	trigger_line_->setRange(0, 100);
	trigger_line_->setValue(50);
	trigger_line_lbl_->setText(tr("50%"));

	QFormLayout *form = new QFormLayout;
	form->addRow(tr("Protocol"), protocol_);
	form->addRow(pages_);
	QHBoxLayout *line_row = new QHBoxLayout;
	line_row->addWidget(trigger_line_);
	line_row->addWidget(trigger_line_lbl_);
	form->addRow(tr("Trigger line"), line_row);
	form->addRow(new QLabel(tr(
		"One-shot Run (existing Run/Stop). Host recipe only. "
		"fx2lafw and SLogic keep stock USB backends. "
		"FPGA pattern unit is not in live SRAM 7c6dceb.")));

	QDialogButtonBox *box = new QDialogButtonBox(
		QDialogButtonBox::Save | QDialogButtonBox::Close, this);
	connect(box, &QDialogButtonBox::accepted, this, &PvlaTrigger::save_recipe);
	connect(box, &QDialogButtonBox::rejected, this, &QDialog::close);
	connect(protocol_, QOverload<int>::of(&QComboBox::currentIndexChanged),
		this, &PvlaTrigger::on_protocol_changed);
	connect(trigger_line_, &QSlider::valueChanged, this, &PvlaTrigger::on_ratio_changed);

	auto bind_pair = [this](QLineEdit *hex, QLineEdit *dec) {
		connect(hex, &QLineEdit::editingFinished, this, [this, hex, dec]() {
			sync_hex_dec(hex, dec, true);
		});
		connect(dec, &QLineEdit::editingFinished, this, [this, hex, dec]() {
			sync_hex_dec(hex, dec, false);
		});
	};
	bind_pair(pat_hex_, pat_dec_);
	bind_pair(i2c_addr_hex_, i2c_addr_dec_);
	bind_pair(i2c_data_hex_, i2c_data_dec_);
	bind_pair(spi_hex_, spi_dec_);
	bind_pair(uart_hex_, uart_dec_);
	bind_pair(par_hex_, par_dec_);

	QVBoxLayout *root = new QVBoxLayout(this);
	root->addLayout(form);
	root->addWidget(box);
	setLayout(root);

	set_pair(pat_hex_, pat_dec_, 0x54);
	set_pair(i2c_addr_hex_, i2c_addr_dec_, 0x50);
	set_pair(i2c_data_hex_, i2c_data_dec_, 0x54);
	set_pair(spi_hex_, spi_dec_, 0x54);
	set_pair(uart_hex_, uart_dec_, 0x54);
	set_pair(par_hex_, par_dec_, 0x54);
	load_recipe();
}

void PvlaTrigger::on_protocol_changed(int index)
{
	pages_->setCurrentIndex(index);
}

void PvlaTrigger::on_ratio_changed(int value)
{
	trigger_line_lbl_->setText(tr("%1%").arg(value));
}

int PvlaTrigger::parse_u8(const QString &text, bool *ok)
{
	QString s = text.trimmed();
	if (s.isEmpty()) {
		if (ok)
			*ok = false;
		return 0;
	}
	int base = 10;
	if (s.startsWith(QLatin1Char('$'))) {
		s = s.mid(1);
		base = 16;
	} else if (s.startsWith(QStringLiteral("0x"), Qt::CaseInsensitive)) {
		s = s.mid(2);
		base = 16;
	} else if (s.endsWith(QLatin1Char('h'), Qt::CaseInsensitive)) {
		s = s.left(s.size() - 1);
		base = 16;
	}
	bool local = false;
	const int n = s.toInt(&local, base);
	if (ok)
		*ok = local && n >= 0 && n <= 255;
	if (!local || n < 0 || n > 255)
		return 0;
	return n;
}

void PvlaTrigger::sync_hex_dec(QLineEdit *hex, QLineEdit *dec, bool from_hex)
{
	if (syncing_)
		return;
	bool ok = false;
	const int n = parse_u8(from_hex ? hex->text() : dec->text(), &ok);
	if (!ok)
		return;
	syncing_ = true;
	set_pair(hex, dec, n);
	syncing_ = false;
}

QString PvlaTrigger::recipe_path() const
{
	const QString dir = QStandardPaths::writableLocation(
		QStandardPaths::GenericDataLocation) + QStringLiteral("/pulseview");
	QDir().mkpath(dir);
	return dir + QStringLiteral("/pvla-trigger-recipe.json");
}

void PvlaTrigger::load_recipe()
{
	QFile f(recipe_path());
	if (!f.open(QIODevice::ReadOnly))
		return;
	const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
	if (!doc.isObject())
		return;
	const QJsonObject o = doc.object();
	const QString proto = o.value(QStringLiteral("protocol")).toString(QStringLiteral("pattern"));
	const int idx = protocol_->findData(proto);
	if (idx >= 0)
		protocol_->setCurrentIndex(idx);
	int pct = o.value(QStringLiteral("trigger_line_pct")).toInt(
		o.value(QStringLiteral("capture_ratio")).toInt(50));
	if (pct < 0)
		pct = 0;
	if (pct > 100)
		pct = 100;
	trigger_line_->setValue(pct);
	set_pair(pat_hex_, pat_dec_, u8_from_json(o.value(QStringLiteral("pattern")), 0x54));
	const QJsonObject i2c = o.value(QStringLiteral("i2c")).toObject();
	set_pair(i2c_addr_hex_, i2c_addr_dec_, u8_from_json(i2c.value(QStringLiteral("address")), 0x50));
	set_pair(i2c_data_hex_, i2c_data_dec_, u8_from_json(i2c.value(QStringLiteral("data")), 0x54));
	set_pair(spi_hex_, spi_dec_, u8_from_json(
		o.value(QStringLiteral("spi")).toObject().value(QStringLiteral("data")), 0x54));
	const QJsonObject uart = o.value(QStringLiteral("uart")).toObject();
	set_pair(uart_hex_, uart_dec_, u8_from_json(uart.value(QStringLiteral("data")), 0x54));
	const int pin = uart_pin_->findText(uart.value(QStringLiteral("pin")).toString(QStringLiteral("rx")));
	if (pin >= 0)
		uart_pin_->setCurrentIndex(pin);
	set_pair(par_hex_, par_dec_, u8_from_json(
		o.value(QStringLiteral("parallel")).toObject().value(QStringLiteral("value")), 0x54));
}

void PvlaTrigger::save_recipe()
{
	bool ok = false;
	auto need = [this, &ok](QLineEdit *hex) {
		const int n = parse_u8(hex->text(), &ok);
		if (!ok) {
			QMessageBox::warning(this, tr("PVLA trigger"),
				tr("8-bit values must be hex (0x54) or decimal (0–255)."));
			return 0;
		}
		return n;
	};
	const int pat = need(pat_hex_);
	if (!ok)
		return;
	const int i2c_a = need(i2c_addr_hex_);
	if (!ok)
		return;
	const int i2c_d = need(i2c_data_hex_);
	if (!ok)
		return;
	const int spi = need(spi_hex_);
	if (!ok)
		return;
	const int uart = need(uart_hex_);
	if (!ok)
		return;
	const int par = need(par_hex_);
	if (!ok)
		return;

	QJsonObject i2c;
	i2c.insert(QStringLiteral("address"), u8_obj(i2c_a));
	i2c.insert(QStringLiteral("data"), u8_obj(i2c_d));
	QJsonObject spi_o;
	spi_o.insert(QStringLiteral("data"), u8_obj(spi));
	QJsonObject uart_o;
	uart_o.insert(QStringLiteral("data"), u8_obj(uart));
	uart_o.insert(QStringLiteral("pin"), uart_pin_->currentText());
	QJsonObject par_o;
	par_o.insert(QStringLiteral("value"), u8_obj(par));
	QJsonObject fpga;
	fpga.insert(QStringLiteral("pattern_unit"), false);
	fpga.insert(QStringLiteral("out_cmd"), false);
	fpga.insert(QStringLiteral("headers"), false);
	fpga.insert(QStringLiteral("note"),
		QStringLiteral("Host-side match. FPGA pattern RTL not in SRAM 7c6dceb."));

	QJsonObject o;
	o.insert(QStringLiteral("version"), 2);
	o.insert(QStringLiteral("driver"), QStringLiteral("pvla"));
	o.insert(QStringLiteral("mode"), QStringLiteral("one-shot"));
	o.insert(QStringLiteral("protocol"), protocol_->currentData().toString());
	o.insert(QStringLiteral("trigger_line_pct"), trigger_line_->value());
	o.insert(QStringLiteral("pattern"), u8_obj(pat));
	o.insert(QStringLiteral("i2c"), i2c);
	o.insert(QStringLiteral("spi"), spi_o);
	o.insert(QStringLiteral("uart"), uart_o);
	o.insert(QStringLiteral("parallel"), par_o);
	o.insert(QStringLiteral("fpga"), fpga);

	QFile f(recipe_path());
	if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
		QMessageBox::warning(this, tr("PVLA trigger"),
			tr("Could not write %1").arg(recipe_path()));
		return;
	}
	f.write(QJsonDocument(o).toJson());
	close();
}

} // namespace dialogs
} // namespace pv
