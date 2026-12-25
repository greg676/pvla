#ifndef PULSEVIEW_PV_DIALOGS_PVLATRIGGER_HPP
#define PULSEVIEW_PV_DIALOGS_PVLATRIGGER_HPP

#include <QCheckBox>
#include <QComboBox>
#include <QDialog>
#include <QLabel>
#include <QLineEdit>
#include <QSlider>
#include <QSpinBox>
#include <QStackedWidget>
#include <QString>

class QWidget;

namespace pv {
namespace dialogs {

class PvlaTrigger : public QDialog
{
	Q_OBJECT

public:
	explicit PvlaTrigger(QWidget *parent = nullptr);

private Q_SLOTS:
	void on_protocol_changed(int index);
	void on_ratio_changed(int value);
	void save_recipe();

private:
	void load_recipe();
	void sync_hex_dec(QLineEdit *hex, QLineEdit *dec, bool from_hex);
	static int parse_u8(const QString &text, bool *ok);
	QString recipe_path() const;

	QComboBox *protocol_;
	QStackedWidget *pages_;
	QLineEdit *pat_hex_;
	QLineEdit *pat_dec_;
	QLineEdit *i2c_addr_hex_;
	QLineEdit *i2c_addr_dec_;
	QLineEdit *i2c_data_hex_;
	QLineEdit *i2c_data_dec_;
	QLineEdit *spi_hex_;
	QLineEdit *spi_dec_;
	QLineEdit *uart_hex_;
	QLineEdit *uart_dec_;
	QComboBox *uart_pin_;
	QLineEdit *par_hex_;
	QLineEdit *par_dec_;
	QSlider *trigger_line_;
	QLabel *trigger_line_lbl_;
	QCheckBox *hw_enable_;
	QSpinBox *n_stages_;
	QComboBox *stage_ch_[4][8];
	QLineEdit *stage_pmin_[4];
	QLineEdit *stage_pmax_[4];
	bool syncing_;
};

} // namespace dialogs
} // namespace pv

#endif // PULSEVIEW_PV_DIALOGS_PVLATRIGGER_HPP
