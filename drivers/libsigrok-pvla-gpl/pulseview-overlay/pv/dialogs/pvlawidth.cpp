#include "pvlawidth.hpp"

#include <QDialogButtonBox>
#include <QFormLayout>
#include <QHBoxLayout>
#include <QPushButton>
#include <QVBoxLayout>

namespace pv {
namespace dialogs {

PvlaWidth::PvlaWidth(uint64_t current_rate_hz, uint64_t current_ratio_pct,
	QWidget *parent) :
	QDialog(parent),
	mode_(new QComboBox(this)),
	channels_note_(new QLabel(this)),
	prefill_slider_(new QSlider(Qt::Horizontal, this)),
	prefill_spin_(new QSpinBox(this))
{
	setWindowTitle(tr("PVLA Capture Width & Prefill"));
	setModal(true);

	mode_->addItem(tr("4-bit @ 400 MS/s  (D0–D3)"), QVariant::fromValue<qulonglong>(400000000ULL));
	mode_->addItem(tr("8-bit @ 200 MS/s  (D0–D7)"), QVariant::fromValue<qulonglong>(200000000ULL));
	mode_->addItem(tr("16-bit @ 100 MS/s (D0–D15)"), QVariant::fromValue<qulonglong>(100000000ULL));
	mode_->addItem(tr("16-bit @ 50 MS/s  (D0–D15)"), QVariant::fromValue<qulonglong>(50000000ULL));
	mode_->addItem(tr("16-bit @ 25 MS/s  (D0–D15)"), QVariant::fromValue<qulonglong>(25000000ULL));
	mode_->addItem(tr("16-bit @ 10 MS/s  (D0–D15)"), QVariant::fromValue<qulonglong>(10000000ULL));

	int sel = mode_->findData(QVariant::fromValue<qulonglong>(current_rate_hz));
	if (sel < 0)
		sel = 1; // 8-bit @ 200 MS/s default
	mode_->setCurrentIndex(sel);

	channels_note_->setWordWrap(true);
	channels_note_->setStyleSheet(QStringLiteral("color: #1565c0;"));

	const int pct = (current_ratio_pct > 100) ? 100 : static_cast<int>(current_ratio_pct);
	prefill_slider_->setRange(0, 100);
	prefill_slider_->setValue(pct);
	prefill_spin_->setRange(0, 100);
	prefill_spin_->setSuffix(QStringLiteral("%"));
	prefill_spin_->setValue(pct);

	connect(prefill_slider_, &QSlider::valueChanged, prefill_spin_, &QSpinBox::setValue);
	connect(prefill_spin_, QOverload<int>::of(&QSpinBox::valueChanged),
		prefill_slider_, &QSlider::setValue);
	connect(mode_, QOverload<int>::of(&QComboBox::currentIndexChanged),
		this, &PvlaWidth::on_mode_changed);

	QHBoxLayout *prefill_row = new QHBoxLayout;
	prefill_row->addWidget(prefill_slider_, 1);
	prefill_row->addWidget(prefill_spin_);

	QFormLayout *form = new QFormLayout;
	form->addRow(tr("Capture width / rate"), mode_);
	form->addRow(QString(), channels_note_);
	form->addRow(tr("Pre-trigger / Prefill"), prefill_row);

	QLabel *hint = new QLabel(tr(
		"Switches PVLA runtime width, sample rate, and pre-trigger ratio over FT601 "
		"(no bitstream rebuild). Enabled channels in the main window and channel "
		"popup update automatically."), this);
	hint->setWordWrap(true);
	hint->setStyleSheet(QStringLiteral("color: #555555;"));

	QDialogButtonBox *box = new QDialogButtonBox(
		QDialogButtonBox::Ok | QDialogButtonBox::Cancel, this);
	if (QPushButton *ok = box->button(QDialogButtonBox::Ok))
		ok->setText(tr("Apply"));
	connect(box, &QDialogButtonBox::accepted, this, &QDialog::accept);
	connect(box, &QDialogButtonBox::rejected, this, &QDialog::reject);

	QVBoxLayout *root = new QVBoxLayout(this);
	root->addLayout(form);
	root->addWidget(hint);
	root->addWidget(box);
	setLayout(root);

	on_mode_changed(mode_->currentIndex());
}

void PvlaWidth::on_mode_changed(int index)
{
	(void)index;
	const uint64_t rate = selected_rate_hz();
	if (rate >= 400000000ULL) {
		channels_note_->setText(tr("Active channels: D0–D3 (4 channels enabled; D4–D15 hidden)."));
	} else if (rate >= 200000000ULL) {
		channels_note_->setText(tr("Active channels: D0–D7 (8 channels enabled; D8–D15 hidden)."));
	} else {
		channels_note_->setText(tr("Active channels: D0–D15 (all 16 channels enabled)."));
	}
}

uint64_t PvlaWidth::selected_rate_hz() const
{
	return static_cast<uint64_t>(mode_->currentData().toULongLong());
}

uint64_t PvlaWidth::selected_ratio_pct() const
{
	return static_cast<uint64_t>(prefill_spin_->value());
}

} // namespace dialogs
} // namespace pv
