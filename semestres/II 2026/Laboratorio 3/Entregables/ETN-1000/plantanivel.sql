-- =====================================================
-- PLANTA DE NIVEL - Script completo (version corregida)
-- Crea el esquema `plantanivel` desde cero.
-- Requiere MySQL 8.0.16+
-- =====================================================

SET @OLD_UNIQUE_CHECKS=@@UNIQUE_CHECKS, UNIQUE_CHECKS=0;
SET @OLD_FOREIGN_KEY_CHECKS=@@FOREIGN_KEY_CHECKS, FOREIGN_KEY_CHECKS=0;
SET @OLD_SQL_MODE=@@SQL_MODE, SQL_MODE='ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';

-- Descomenta la siguiente linea SOLO si quieres borrar una version anterior:
-- DROP SCHEMA IF EXISTS `plantanivel`;

CREATE SCHEMA IF NOT EXISTS `plantanivel` DEFAULT CHARACTER SET utf8 ;
USE `plantanivel` ;

-- -----------------------------------------------------
-- Table `plantanivel`.`Operadores`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `plantanivel`.`Operadores` (
  `matricula` VARCHAR(20) NOT NULL,
  `ci` VARCHAR(20) NOT NULL,
  `username` VARCHAR(50) NOT NULL,
  `nombres` VARCHAR(50) NOT NULL,
  `ap_paterno` VARCHAR(50) NULL,
  `ap_materno` VARCHAR(50) NULL,
  `celular` VARCHAR(20) NULL,
  PRIMARY KEY (`matricula`),
  UNIQUE INDEX `ci_UNIQUE` (`ci` ASC) VISIBLE,
  UNIQUE INDEX `username_UNIQUE` (`username` ASC) VISIBLE)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `plantanivel`.`Planta`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `plantanivel`.`Planta` (
  `id_planta` INT NOT NULL AUTO_INCREMENT,
  `nombre_planta` VARCHAR(30) NOT NULL,
  `estado_planta` VARCHAR(30) NOT NULL,
  PRIMARY KEY (`id_planta`))
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `plantanivel`.`manipulada`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `plantanivel`.`manipulada` (
  `id_operacion` INT NOT NULL AUTO_INCREMENT,
  `tin_operacion` TIMESTAMP NOT NULL,
  `tout_operacion` TIMESTAMP NULL DEFAULT NULL,
  `modo_operacion` VARCHAR(20) NOT NULL,
  `Operadores_matricula` VARCHAR(20) NOT NULL,
  `Planta_id_planta` INT NOT NULL,
  PRIMARY KEY (`id_operacion`),
  INDEX `fk_manipulada_Operadores_idx` (`Operadores_matricula` ASC) VISIBLE,
  INDEX `fk_manipulada_Planta1_idx` (`Planta_id_planta` ASC) VISIBLE,
  CONSTRAINT `fk_manipulada_Operadores`
    FOREIGN KEY (`Operadores_matricula`)
    REFERENCES `plantanivel`.`Operadores` (`matricula`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_manipulada_Planta1`
    FOREIGN KEY (`Planta_id_planta`)
    REFERENCES `plantanivel`.`Planta` (`id_planta`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `plantanivel`.`Dispositivos_campo`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `plantanivel`.`Dispositivos_campo` (
  `id_disp` INT NOT NULL AUTO_INCREMENT,
  `tag_isa` VARCHAR(45) NOT NULL,
  `nombre_disp` VARCHAR(45) NOT NULL,
  `estado_disp` VARCHAR(45) NOT NULL,
  `fabricante` VARCHAR(100) NULL,
  `codigo` VARCHAR(45) NULL,
  `unidad` VARCHAR(20) NULL,
  `tipo_disp` VARCHAR(20) NOT NULL,
  `Planta_id_planta` INT NOT NULL,
  PRIMARY KEY (`id_disp`),
  UNIQUE INDEX `tag_isa_UNIQUE` (`tag_isa` ASC) VISIBLE,
  INDEX `fk_Dispositivos_campo_Planta1_idx` (`Planta_id_planta` ASC) VISIBLE,
  CONSTRAINT `fk_Dispositivos_campo_Planta1`
    FOREIGN KEY (`Planta_id_planta`)
    REFERENCES `plantanivel`.`Planta` (`id_planta`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `chk_tipo_disp`
    CHECK (`tipo_disp` IN ('SENSOR', 'ACTUADOR')))
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `plantanivel`.`Sensores`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `plantanivel`.`Sensores` (
  `rango_min` DOUBLE NOT NULL,
  `rango_max` DOUBLE NOT NULL,
  `Dispositivos_campo_id_disp` INT NOT NULL,
  PRIMARY KEY (`Dispositivos_campo_id_disp`),
  CONSTRAINT `fk_Sensores_Dispositivos_campo1`
    FOREIGN KEY (`Dispositivos_campo_id_disp`)
    REFERENCES `plantanivel`.`Dispositivos_campo` (`id_disp`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `plantanivel`.`Actuadores`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `plantanivel`.`Actuadores` (
  `tiempo_funcionamiento` DOUBLE NOT NULL,
  `estado_accionamiento` DOUBLE NOT NULL,
  `Dispositivos_campo_id_disp` INT NOT NULL,
  PRIMARY KEY (`Dispositivos_campo_id_disp`),
  CONSTRAINT `fk_Actuadores_Dispositivos_campo1`
    FOREIGN KEY (`Dispositivos_campo_id_disp`)
    REFERENCES `plantanivel`.`Dispositivos_campo` (`id_disp`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `plantanivel`.`Lectura`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `plantanivel`.`Lectura` (
  `id_lectura` INT NOT NULL AUTO_INCREMENT,
  `time_stamp` TIMESTAMP NOT NULL,
  `valor` DOUBLE NOT NULL,
  `tipo_valor` VARCHAR(10) NOT NULL,
  `Dispositivos_campo_id_disp` INT NOT NULL,
  PRIMARY KEY (`id_lectura`),
  INDEX `fk_Lectura_Dispositivos_campo1_idx` (`Dispositivos_campo_id_disp` ASC) VISIBLE,
  CONSTRAINT `fk_Lectura_Dispositivos_campo1`
    FOREIGN KEY (`Dispositivos_campo_id_disp`)
    REFERENCES `plantanivel`.`Dispositivos_campo` (`id_disp`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `plantanivel`.`Alarmas`  (relacion 1:1 con Lectura)
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `plantanivel`.`Alarmas` (
  `id_alarma` BIGINT NOT NULL AUTO_INCREMENT,
  `tipo_alarma` VARCHAR(45) NOT NULL,
  `estado` VARCHAR(45) NOT NULL,
  `time_alarma` TIMESTAMP(3) NOT NULL,
  `Lectura_id_lectura` INT NOT NULL,
  PRIMARY KEY (`id_alarma`),
  UNIQUE INDEX `Lectura_id_lectura_UNIQUE` (`Lectura_id_lectura` ASC) VISIBLE,
  CONSTRAINT `fk_Alarmas_Lectura1`
    FOREIGN KEY (`Lectura_id_lectura`)
    REFERENCES `plantanivel`.`Lectura` (`id_lectura`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `plantanivel`.`establecen`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `plantanivel`.`establecen` (
  `id_accion` INT NOT NULL AUTO_INCREMENT,
  `fecha_modificacion` TIMESTAMP(3) NOT NULL,
  `setpoint` DOUBLE NOT NULL,
  `setpoint_anterior` DOUBLE NOT NULL,
  `Actuadores_Dispositivos_campo_id_disp` INT NOT NULL,
  `Operadores_matricula` VARCHAR(20) NOT NULL,
  PRIMARY KEY (`id_accion`),
  INDEX `fk_establecen_Actuadores1_idx` (`Actuadores_Dispositivos_campo_id_disp` ASC) VISIBLE,
  INDEX `fk_establecen_Operadores1_idx` (`Operadores_matricula` ASC) VISIBLE,
  CONSTRAINT `fk_establecen_Actuadores1`
    FOREIGN KEY (`Actuadores_Dispositivos_campo_id_disp`)
    REFERENCES `plantanivel`.`Actuadores` (`Dispositivos_campo_id_disp`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_establecen_Operadores1`
    FOREIGN KEY (`Operadores_matricula`)
    REFERENCES `plantanivel`.`Operadores` (`matricula`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


SET SQL_MODE=@OLD_SQL_MODE;
SET FOREIGN_KEY_CHECKS=@OLD_FOREIGN_KEY_CHECKS;
SET UNIQUE_CHECKS=@OLD_UNIQUE_CHECKS;
