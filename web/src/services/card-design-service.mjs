import sharp from 'sharp';
import { HttpError } from '../errors/http-error.mjs';

export class CardDesignProcessor {
  static MAX_BYTES = 8 * 1024 * 1024;
  static MAX_INPUT_PIXELS = 40_000_000;
  static TARGET_WIDTH = 1080;
  static TARGET_HEIGHT = 680;
  static JPEG_QUALITY = 90;
  static ALLOWED_FORMATS = ['png', 'jpeg', 'webp'];

  async processBase64Image(encodedImage) {
    try {
      const bytes = Buffer.from(encodedImage, 'base64');
      if (bytes.length > CardDesignProcessor.MAX_BYTES) {
        throw new HttpError(413, 'Выберите изображение до 8 МБ.');
      }

      const image = sharp(bytes, { limitInputPixels: CardDesignProcessor.MAX_INPUT_PIXELS });
      const { format } = await image.metadata();
      if (!CardDesignProcessor.ALLOWED_FORMATS.includes(format)) {
        throw new HttpError(400, 'Выберите изображение JPG, PNG или WebP.');
      }

      return await image
        .rotate()
        .resize(CardDesignProcessor.TARGET_WIDTH, CardDesignProcessor.TARGET_HEIGHT, { fit: 'cover' })
        .jpeg({ quality: CardDesignProcessor.JPEG_QUALITY })
        .toBuffer();
    } catch (error) {
      if (error.publicStatus === 413) {
        throw error;
      }
      throw new HttpError(400, 'Выберите изображение JPG, PNG или WebP.');
    }
  }
}
