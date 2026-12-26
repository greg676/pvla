#ifndef PULSEVIEW_PV_DIALOGS_PVLATRIGGER_HPP
#define PULSEVIEW_PV_DIALOGS_PVLATRIGGER_HPP

#include <QCheckBox>
#include <QComboBox>
#include <QDialog>
#include <QLabel>
#include <QLineEdit>
#include <QPushButton>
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
	explicit PvlaTrigger(int active_width = 16, QWidget *parent = nullptr);

private Q_SLOTS:
	void on_protocol_changed(int index);
	void on_ratio_changed(int value);
	void update_hw_notice();
	void on_use_pattern_toggled(bool on);
	void on_hw_enable_toggled(bool on);
	void save_recipe();
	void clear_recipe();

private:
	void load_recipe();
	void update_recipe_status();
	void apply_width_visibility();
	void apply_mode_enable();
	int pattern_value() const;
	void showEvent(QShowEvent *event) override;
	void sync_hex_dec(QLineEdit *hex, QLineEdit *dec, bool from_hex);
	static int parse_u8(const QString &text, bool *ok);
	QString recipe_path() const;

	int active_width_;
	QLabel *status_pill_;
	QLabel *recipe_status_;
	QPushButton *clear_recipe_btn_;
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
	QCheckBox *use_pattern_;
	QCheckBox *hw_enable_;
	QSpinBox *n_stages_;
	QLabel *hw_legend_;
	QLabel *col_hdr_[16];
	QComboBox *stage_ch_[4][16];
	QLineEdit *stage_pmin_[4];
	QLineEdit *stage_pmax_[4];
	QLabel *hw_warning_lbl_;
	bool syncing_;
};

} // namespace dialogs
} // namespace pv

#endif // PULSEVIEW_PV_DIALOGS_PVLATRIGGER_HPP
