#ifndef PULSEVIEW_PV_DIALOGS_PVLAWIDTH_HPP
#define PULSEVIEW_PV_DIALOGS_PVLAWIDTH_HPP

#include <cstdint>

#include <QComboBox>
#include <QDialog>
#include <QLabel>
#include <QSlider>
#include <QSpinBox>

class QWidget;

namespace pv {
namespace dialogs {

class PvlaWidth : public QDialog
{
	Q_OBJECT

public:
	explicit PvlaWidth(uint64_t current_rate_hz, uint64_t current_ratio_pct,
		QWidget *parent = nullptr);

	uint64_t selected_rate_hz() const;
	uint64_t selected_ratio_pct() const;

private Q_SLOTS:
	void on_mode_changed(int index);

private:
	QComboBox *mode_;
	QLabel *channels_note_;
	QSlider *prefill_slider_;
	QSpinBox *prefill_spin_;
};

} // namespace dialogs
} // namespace pv

#endif // PULSEVIEW_PV_DIALOGS_PVLAWIDTH_HPP
