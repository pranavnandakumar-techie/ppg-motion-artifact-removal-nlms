#include <Wire.h>
#include "MAX30105.h"                       // SparkFun library, drives the MAX30102

#define LED_CURRENT 0x24                    // PPG LED brightness (tune on your finger)
const uint8_t IMU_ADDR = 0x68;              // motion sensor address (scanner found 0x68)
const float   G_PER_COUNT = 1.0f / 8192.0f; // +-4 g range: 8192 counts per g

MAX30105 ppg;
unsigned long sample_count = 0;

void imuWrite(uint8_t reg, uint8_t val) {
  Wire.beginTransmission(IMU_ADDR);
  Wire.write(reg);
  Wire.write(val);
  Wire.endTransmission();
}

bool imuRead(float &x, float &y, float &z) {
  Wire.beginTransmission(IMU_ADDR);
  Wire.write(0x3B);                         // first accelerometer data register
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom(IMU_ADDR, (uint8_t)6) != 6) return false;
  uint8_t b[6];
  for (int i = 0; i < 6; i++) b[i] = Wire.read();
  x = (int16_t)((b[0] << 8) | b[1]) * G_PER_COUNT * 9.80665f;   // m/s^2
  y = (int16_t)((b[2] << 8) | b[3]) * G_PER_COUNT * 9.80665f;
  z = (int16_t)((b[4] << 8) | b[5]) * G_PER_COUNT * 9.80665f;
  return true;
}

void setup() {
  Serial.begin(115200);
  delay(1000);
  Wire.begin(21, 22);

  Wire.beginTransmission(IMU_ADDR);
  Wire.write(0x75);                         // WHO_AM_I register
  Wire.endTransmission(false);
  Wire.requestFrom(IMU_ADDR, (uint8_t)1);
  uint8_t id = Wire.read();
  if (id != 0x68 && id != 0x70 && id != 0x71 && id != 0x73) {
    while (1) {
      Serial.printf("# Motion sensor not found (read 0x%02X). Check its 4 wires.\n", id);
      delay(1000);
    }
  }
  Serial.printf("# motion chip id: 0x%02X OK\n", id);

  imuWrite(0x6B, 0x00);   // wake up (it starts asleep)
  imuWrite(0x1A, 0x03);   // low-pass filter, about 44 Hz
  imuWrite(0x19, 0x04);   // 200 Hz output rate
  imuWrite(0x1C, 0x08);   // accelerometer range +-4 g

  if (!ppg.begin(Wire, I2C_SPEED_FAST)) {
    while (1) {
      Serial.println("# MAX30102 not found. Check its 4 wires.");
      delay(1000);
    }
  }
  ppg.setup(LED_CURRENT, 1, 2, 100, 411, 16384);   // red+IR at 100 Hz

  Serial.println("n,t_us,red,ir,x,y,z");
}

void loop() {
  ppg.check();                              // ask the MAX30102 for new samples
  while (ppg.available()) {
    unsigned long t   = micros();
    unsigned long red = ppg.getFIFORed();
    unsigned long ir  = ppg.getFIFOIR();
    ppg.nextSample();

    float x, y, z;
    if (!imuRead(x, y, z)) { x = y = z = NAN; }

    Serial.print(sample_count++); Serial.print(',');
    Serial.print(t);              Serial.print(',');
    Serial.print(red);            Serial.print(',');
    Serial.print(ir);             Serial.print(',');
    Serial.print(x, 3);           Serial.print(',');
    Serial.print(y, 3);           Serial.print(',');
    Serial.println(z, 3);
  }
}
